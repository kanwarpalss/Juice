import AppKit
import JuiceCore

// Test providers return controlled snapshots. No account or network access is needed.
final class TestProvider: UsageProvider {
    let name: String
    var immediate: ProviderState?
    private(set) var requests = 0
    private var pending: ((ProviderState) -> Void)?

    init(_ name: String) { self.name = name }

    func fetch(completion: @escaping (ProviderState) -> Void) {
        check(pending == nil, "\(name) should have only one request at a time")
        requests += 1
        if let immediate {
            completion(immediate)
        } else {
            pending = completion
        }
    }

    func reply(_ state: ProviderState) {
        guard let completion = pending else { fatalError("No pending request for \(name)") }
        pending = nil
        DispatchQueue.global().async { completion(state) }
    }
}

func check(_ condition: @autoclosure () -> Bool, _ description: String) {
    guard condition() else {
        FileHandle.standardError.write(Data("Refresh check failed: \(description)\n".utf8))
        exit(1)
    }
}

func waitFor(_ description: String, _ condition: () -> Bool) {
    let deadline = Date().addingTimeInterval(3)
    while !condition(), Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
    check(condition(), description)
}

func usage(_ percent: Double, reset: Date, weekly: Bool = false) -> ProviderState {
    var windows = [JuiceCore.Window(label: "Session (5h)", usedPercent: percent, resetsAt: reset, duration: 18_000)]
    if weekly {
        windows.append(JuiceCore.Window(label: "Weekly (7d)", usedPercent: 32, resetsAt: reset, duration: 604_800))
    }
    return .ok(planLabel: nil, windows: windows, rateLimited: false)
}

func descendants(_ view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants)
}

let codex = TestProvider("ChatGPT")
let claude = TestProvider("Claude")
claude.immediate = .notConnected("Claude is disconnected.")
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let delegate = AppDelegate(providers: [codex, claude])
delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

let popover = delegate.popover
let statusButton = delegate.statusItem.button!
let panel = popover.contentViewController!.view
let reload = descendants(panel).compactMap { $0 as? NSButton }.first { $0.toolTip == "Refresh usage" }!
let originalReset = Date().addingTimeInterval(1_820)
let nextReset = Date().addingTimeInterval(6_320)

func labels() -> [String] {
    descendants(panel).compactMap { $0 as? NSTextField }.filter { !$0.isHidden }.map(\.stringValue)
}

func waitForOpenRows(_ description: String, _ condition: () -> Bool) {
    waitFor(description) { popover.isShown && condition() }
}

codex.reply(usage(7, reset: originalReset, weekly: true))
waitFor("startup finishes without opening the popover") { reload.isEnabled && labels().contains("7% used") }
claude.immediate = nil
statusButton.performClick(nil)
waitForOpenRows("first open starts both requests") { codex.requests == 2 && claude.requests == 2 }
check(!reload.isEnabled, "reload is busy until the current request finishes")

statusButton.performClick(nil)
waitFor("second carton click closes the popover") { !popover.isShown }
statusButton.performClick(nil)
waitForOpenRows("reopening joins a request already in flight") { labels().contains("Refreshing…") }
check(codex.requests == 2 && claude.requests == 2, "reopening did not duplicate an unfinished request")

codex.reply(usage(64, reset: nextReset, weekly: true))
let expectedUsage = ProcessInfo.processInfo.environment["JUICE_REFRESH_TEST_FAIL"] == "1" ? "65% used" : "64% used"
waitForOpenRows("the fetched Codex percentage and reset apply before Claude replies") {
    labels().contains(expectedUsage) && labels().contains { $0.hasSuffix("(in 1h 45m)") }
}
check(!labels().contains("7% used") && !reload.isEnabled, "the old quota disappears while the sibling is still loading")
check(statusButton.toolTip?.contains("64% used") == true, "the carton tooltip uses the same snapshot as the rows")
claude.reply(usage(24, reset: originalReset))
waitForOpenRows("the sibling result appears and the busy state ends") { reload.isEnabled && labels().contains("24% used") }

let twoWindowHeight = popover.contentSize.height
reload.performClick(nil)
check(codex.requests == 3 && claude.requests == 3, "reload starts both requests immediately while open")
codex.reply(.notConnected("Test Codex sign-in required."))
waitForOpenRows("a failed sign-in replaces both quota rows in place") {
    labels().contains("Test Codex sign-in required.") && !labels().contains("64% used") && !labels().contains("Weekly (7d)")
}
check(popover.contentSize.height < twoWindowHeight, "the open popover fits the new provider shape")
check(labels().contains("24% used"), "an error does not drop the other provider's last reading")
check(descendants(panel).compactMap { $0 as? NSButton }.contains { $0.title == "Reconnect ChatGPT…" },
      "a sign-in failure immediately supplies the reconnect action")
claude.reply(.failed("Test Claude request failed."))
waitForOpenRows("both failures settle without closing the popover") { reload.isEnabled && labels().contains("Test Claude request failed.") }

statusButton.performClick(nil)
waitFor("the popover closes normally after an error") { !popover.isShown }
statusButton.performClick(nil)
waitForOpenRows("quick reopen after failure starts a new request") { codex.requests == 4 && claude.requests == 4 }
codex.reply(usage(41, reset: nextReset))
claude.reply(usage(12, reset: originalReset))
waitForOpenRows("recovery replaces both errors with the new usage windows") {
    reload.isEnabled && labels().contains("41% used") && labels().contains("12% used")
}
check(!labels().contains("Weekly (7d)"), "a removed window does not reappear after recovery")
popover.performClose(nil)
print("Juice native refresh checks passed.")
