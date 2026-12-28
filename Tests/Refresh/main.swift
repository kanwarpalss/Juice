import AppKit
import JuiceCore
import LocalAuthentication
import Security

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
    var windows = [JuiceCore.Window(label: "Session", usedPercent: percent, resetsAt: reset, duration: 18_000)]
    if weekly {
        windows.append(JuiceCore.Window(label: "Weekly", usedPercent: 32, resetsAt: reset.addingTimeInterval(345_600), duration: 604_800))
    }
    return .ok(planLabel: nil, windows: windows, rateLimited: false)
}

func descendants(_ view: NSView) -> [NSView] {
    view.subviews + view.subviews.flatMap(descendants)
}

for status in [errSecInteractionNotAllowed, errSecAuthFailed, errSecItemNotFound, errSecSuccess] {
    var attempts = 0
    let result = Keychain.read(account: "test-only") { query, _ in
        attempts += 1
        var allowed: DarwinBoolean = true
        check(SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess && !allowed.boolValue,
              "login Keychain interaction is disabled during automatic reads")
        let context = (query as NSDictionary)[kSecUseAuthenticationContext] as? LAContext
        check(context?.interactionNotAllowed == true, "automatic access must never present a dialog")
        return status
    }
    check(attempts == 1, "no interactive fallback or retry")
    check(result == (status == errSecItemNotFound ? .missing : .blocked), "denied or unreadable is distinct from absent")
}

// Synthetic helper responses. Fail closed even if an error includes usage headers.
func response(_ status: Int, _ value: String = "0.25") -> ProviderState {
    let json = #"{"status":"\#(status)","anthropic-ratelimit-unified-5h-utilization":"\#(value)"}"#
    return AnthropicProvider.decode(status: 0, data: Data(json.utf8))
}
for status: Int32 in [10, 11] {
    guard case .notConnected(let message) = AnthropicProvider.decode(status: status, data: Data())
    else { fatalError("Missing and blocked must be actionable") }
    check((message == AnthropicProvider.blockedMessage) == (status == 11), "only blocked offers authorization")
}
for status in [401, 403] {
    guard case .notConnected = response(status) else { fatalError("Rejected sign-in") }
}
for result in [response(500), response(200, "bad"), response(429, ""), response(999),
               AnthropicProvider.decode(status: 0, data: Data("{}".utf8)),
               AnthropicProvider.decode(status: -1, data: Data())] {
    guard case .failed = result else { fatalError("Invalid response must fail") }
}
for status in [200, 429] {
    guard case let .ok(_, windows, limited) = response(status) else { fatalError("Missing usage") }
    check(windows.first?.usedPercent == 25 && limited == (status == 429), "usage under rate limiting")
}

let baseline = Date()
let referenceWindow = JuiceCore.Window(label: "Session", usedPercent: 38,
                                       resetsAt: baseline.addingTimeInterval(13_500), duration: 18_000)
let referenceSection = ProviderSectionView(snapshot: ProviderSnapshot(name: "Claude",
    state: .ok(planLabel: nil, windows: [referenceWindow], rateLimited: false), fetchedAt: baseline), now: baseline)
func boldText(_ field: NSTextField) -> String {
    let label = field.attributedStringValue
    var result = ""
    label.enumerateAttribute(.font, in: NSRange(location: 0, length: label.length)) { value, range, _ in
        if let font = value as? NSFont, font.fontDescriptor.symbolicTraits.contains(.bold) {
            result += label.attributedSubstring(from: range).string
        }
    }
    return result
}
let sessionField = descendants(referenceSection).compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Resets in ") }!
check(boldText(sessionField) == "3h 45m", "only the duration is bold")
let marker = descendants(referenceSection).compactMap { $0 as? ProgressBarView }.first!
check(marker.timeLeft == 75 && marker.toolTip?.contains("62% left") == true, "time and quota have independent fills")
referenceSection.updateResetLabels(now: baseline.addingTimeInterval(15))
check(abs((marker.timeLeft ?? 0) - (75 - 15.0 / 180)) < 0.00001, "clock tick advances marker")
referenceSection.updateResetLabels(now: baseline.addingTimeInterval(12_900))
check(boldText(sessionField) == "10m", "minutes stay bold after a tick")
referenceSection.updateResetLabels(now: baseline.addingTimeInterval(13_500))
check(boldText(sessionField).isEmpty, "expiry clears bold styling")
check(marker.timeLeft == nil && marker.toolTip == "62% left", "expiry hides marker without guessing a refill")

let weeklyWindow = JuiceCore.Window(label: "Weekly Opus", usedPercent: 32,
                                    resetsAt: baseline.addingTimeInterval(86_400), duration: 604_800)
let weeklySection = ProviderSectionView(snapshot: ProviderSnapshot(name: "Claude",
    state: .ok(planLabel: nil, windows: [weeklyWindow], rateLimited: false), fetchedAt: baseline), now: baseline)
let weeklyField = descendants(weeklySection).compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Resets in ") }!
check(weeklyField.stringValue.hasPrefix("Resets in 1d 0h ["), "weekly row starts at the day boundary")
check(boldText(weeklyField) == "1d 0h", "weekly date and prefix stay regular")
weeklySection.updateResetLabels(now: baseline.addingTimeInterval(1))
check(weeklyField.stringValue.hasPrefix("Resets in 23h [") && weeklyField.toolTip == weeklyField.stringValue,
      "open weekly row and tooltip cross the day boundary together")

// The bracketed next-year date is longer than the ordinary weekly fixture.
let yearEnd = ISO8601DateFormatter().date(from: "2026-12-31T18:25:00Z")!
for seconds in [600.0, 604_800] {
    let window = JuiceCore.Window(label: "Weekly", usedPercent: 32,
                                  resetsAt: yearEnd.addingTimeInterval(seconds), duration: 604_800)
    let section = ProviderSectionView(snapshot: ProviderSnapshot(name: "ChatGPT",
        state: .ok(planLabel: nil, windows: [window], rateLimited: false), fetchedAt: yearEnd), now: yearEnd)
    let field = descendants(section).compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("Resets in ") }!
    check((field.cell?.cellSize.width ?? 0) <= field.frame.width,
          "next-year weekly date must fit completely: \(field.stringValue)")
}

// The title and legend form one compact group, including while refreshing.
let header = MenuHeaderView(remainingPercent: 56) {}
let headerLabels = header.subviews.compactMap { $0 as? NSTextField }
let headerTitle = headerLabels.first { $0.stringValue == "Juice" }!
let headerLegend = headerLabels.first { $0.stringValue == MenuText.paceLegend }!
let headerStatus = headerLabels.first { $0.stringValue == "Refreshing…" }!
let headerReload = header.subviews.compactMap { $0 as? MenuReloadButton }.first!
if ProcessInfo.processInfo.environment["JUICE_HEADER_TEST_FAIL"] == "1" {
    headerTitle.frame.size.width = 120
    headerLegend.frame.origin.x = headerTitle.frame.maxX + 8
}
let titleFrame = headerTitle.frame
let legendFrame = headerLegend.frame
let reloadFrame = headerReload.frame
let headerReloadButton = descendants(headerReload).compactMap { $0 as? NSButton }.first!
for appearance in [NSAppearance.Name.aqua, .darkAqua] {
    header.appearance = NSAppearance(named: appearance)
    for refreshing in [false, true, false] {
        header.setRefreshing(refreshing)
        header.layoutSubtreeIfNeeded()
        let gap = headerLegend.frame.minX - headerTitle.frame.maxX
        check(abs(gap - 8) < 0.01, "Juice and its legend have a small, consistent gap")
        check(headerTitle.frame.midY == headerLegend.frame.midY, "header text stays vertically aligned")
        check(!headerTitle.frame.intersects(headerLegend.frame), "header text frames cannot overlap")
        for field in [headerTitle, headerLegend] {
            let needed = field.fittingSize
            check(needed.width > 0 && field.frame.width >= needed.width
                  && field.frame.width <= ceil(needed.width) + 0.5 && field.frame.height >= needed.height,
                  "header labels fit their text without a large empty box")
            check(header.bounds.contains(field.frame), "complete header text stays inside the popover")
        }
        check(headerStatus.isHidden != refreshing, "refresh status follows the current state")
        check(headerReload.frame == reloadFrame && headerReloadButton.isEnabled != refreshing,
              "reload control keeps its position and follows the refresh state")
        if refreshing {
            check(headerLegend.frame.maxX + 12 <= headerStatus.frame.minX,
                  "legend stays separate from the refreshing message")
            check(headerStatus.frame.maxX + 4 <= headerReload.frame.minX,
                  "refreshing message stays separate from the reload control")
        }
        check(headerTitle.frame == titleFrame && headerLegend.frame == legendFrame,
              "header grouping stays aligned when refresh starts and ends")
    }
}

let codex = TestProvider("ChatGPT")
let claude = TestProvider("Claude")
claude.immediate = .notConnected(AnthropicProvider.blockedMessage)
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
check(menuProviders().map(\.name) == SessionJuice.providerOrder, "provider order matches the carton")
let delegate = AppDelegate(providers: [claude, codex])
delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

let popover = delegate.popover
let statusButton = delegate.statusItem.button!
let panel = popover.contentViewController!.view
waitFor("the status item has entered the menu bar") { statusButton.window?.frame.isEmpty == false }
RunLoop.main.run(until: Date().addingTimeInterval(0.5))
let reload = descendants(panel).compactMap { $0 as? NSButton }.first { $0.toolTip == "Refresh usage" }!
let originalReset = Date().addingTimeInterval(16_820)
let nextReset = Date().addingTimeInterval(6_320)

func labels() -> [String] {
    descendants(panel).compactMap { $0 as? NSTextField }.filter { !$0.isHidden }.map(\.stringValue)
}

func waitForOpenRows(_ description: String, _ condition: () -> Bool) {
    waitFor(description) { popover.isShown && condition() }
}

codex.reply(usage(7, reset: originalReset, weekly: true))
waitFor("startup finishes without opening the popover") { reload.isEnabled && labels().contains("93% left") }
check(descendants(panel).compactMap { $0 as? NSButton }.contains { $0.title == "Allow Claude…" },
      "blocked access offers permission without replacing the saved sign-in")
claude.immediate = nil
var cartonFrame: NSRect { statusButton.window!.convertToScreen(statusButton.convert(statusButton.bounds, to: nil)) }
var cartonPoint: NSPoint { NSPoint(x: cartonFrame.midX, y: cartonFrame.midY) }
func clickCarton() {
    sendClick(to: statusButton.window!, at: statusButton.window!.convertPoint(fromScreen: cartonPoint))
}
clickCarton()
waitForOpenRows("first open starts both requests") { codex.requests == 2 && claude.requests == 2 }
check(!reload.isEnabled, "reload is busy until the current request finishes")

check(!cartonFrame.isEmpty, "the status button has a screen position")
// The menu bar can report the press globally before delivering the button action.
delegate.handleGlobalClick(at: cartonPoint)
check(popover.isShown, "the outside monitor must leave the carton click to the button")
let mask = NSEvent.EventTypeMask(rawValue: UInt64(statusButton.sendAction(on: .leftMouseDown)))
check(mask.contains(.leftMouseDown) && !mask.contains(.leftMouseUp), "one action on press only")
clickCarton()
RunLoop.main.run(until: Date().addingTimeInterval(0.1))
check(!popover.isShown, "second carton click stays closed after both deliveries")
clickCarton()
waitForOpenRows("reopening joins a request already in flight") { labels().contains("Refreshing…") }
check(codex.requests == 2 && claude.requests == 2, "reopening did not duplicate an unfinished request")

codex.reply(usage(64, reset: nextReset, weekly: true))
let expectedUsage = ProcessInfo.processInfo.environment["JUICE_REFRESH_TEST_FAIL"] == "1" ? "35% left" : "36% left"
waitForOpenRows("the fetched Codex percentage and reset apply before Claude replies") {
    labels().contains(expectedUsage) && labels().contains("Resets in 1h 45m")
}
check(!labels().contains("93% left") && !reload.isEnabled, "the old quota disappears while the sibling is still loading")
check(statusButton.toolTip?.contains("36% left") == true, "the carton tooltip uses the same snapshot as the rows")
claude.reply(usage(24, reset: originalReset, weekly: true))
waitForOpenRows("the sibling result appears and the busy state ends") { reload.isEnabled && labels().contains("76% left") }

check(labels().filter { ["Claude", "ChatGPT"].contains($0) } == ["Claude", "ChatGPT"], "simple headings in order")
check(labels().filter { $0.hasPrefix("Resets in ") }.count == 4, "every quota row leads with the countdown")
check(labels().filter { $0.hasPrefix("Resets in ") && !$0.contains(" [") }.count == 2,
      "both session rows show just the countdown")
check(labels().filter { $0.hasPrefix("Resets in ") && $0.contains(" [") && $0.hasSuffix("]") }.count == 2,
      "both weekly rows bracket the date after the countdown")
let expectedAverage = (76.0 + 36.0) / 2
check(statusButton.toolTip?.contains("\(Format.percent(expectedAverage)) average remaining") == true,
      "the carton averages both five-hour remainders, excluding weekly quotas")
func pixels(_ image: NSImage) -> Data? {
    guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff) else { return nil }
    return bitmap.representation(using: .png, properties: [:])
}
check(statusButton.image?.isTemplate == true, "carton uses the macOS menu bar template appearance")
let actualCarton = statusButton.image.flatMap(pixels)
let expectedCarton = pixels(CartonIcon.image(remainingPercent: expectedAverage))
check(actualCarton != nil && expectedCarton != nil && actualCarton == expectedCarton,
      "the actual menu bar carton is filled to the same five-hour average as its tooltip")
for section in panel.subviews.compactMap({ $0 as? ProviderSectionView }) {
    for field in descendants(section).compactMap({ $0 as? NSTextField }) where field.stringValue.hasPrefix("Resets in ") {
        check(field.toolTip == field.stringValue, "reset tooltip matches the complete row")
        check((field.cell?.cellSize.width ?? 0) <= field.frame.width,
              "the complete reset countdown and bracketed date fit without truncation: \(field.stringValue)")
    }
}
let logos = panel.subviews.compactMap { $0 as? ProviderSectionView }.compactMap {
    $0.subviews.compactMap { ($0 as? NSImageView)?.image }.first
}
check(logos.count == 2 && !logos[0].isTemplate && logos[1].isTemplate,
      "Claude keeps its original color and ChatGPT adapts to the appearance")
check(logos.allSatisfy { $0.isValid && $0.size == NSSize(width: 18, height: 18) },
      "both provider marks load at the heading size")
if let directory = ProcessInfo.processInfo.environment["JUICE_PREVIEW"] {
    let productionHeader = panel.subviews.compactMap { $0 as? MenuHeaderView }.first!
    for name in [NSAppearance.Name.aqua, .darkAqua] {
        panel.appearance = NSAppearance(named: name)
        for refreshing in [false, true] {
            productionHeader.setRefreshing(refreshing)
            panel.display()
            let bitmap = panel.bitmapImageRepForCachingDisplay(in: panel.bounds)!
            panel.cacheDisplay(in: panel.bounds, to: bitmap)
            let preview = NSImage(size: panel.bounds.size)
            preview.lockFocus()
            (name == .aqua ? NSColor.white : NSColor(white: 0.16, alpha: 1)).setFill()
            panel.bounds.fill()
            bitmap.draw(in: panel.bounds, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: false, hints: nil)
            preview.unlockFocus()
            let suffix = refreshing ? "-refreshing" : ""
            try NSBitmapImageRep(data: preview.tiffRepresentation!)!.representation(using: .png, properties: [:])!.write(to:
                URL(fileURLWithPath: directory).appendingPathComponent(name.rawValue + suffix + ".png"))
        }
    }
    productionHeader.setRefreshing(false)
}
let twoWindowHeight = popover.contentSize.height
reload.performClick(nil)
check(codex.requests == 3 && claude.requests == 3, "reload starts both requests immediately while open")
codex.reply(.notConnected("Test Codex sign-in required."))
waitForOpenRows("a failed sign-in replaces both quota rows in place") {
    labels().contains("Test Codex sign-in required.") && !labels().contains("36% left") && labels().filter { $0 == "Weekly" }.count == 1
}
check(popover.contentSize.height < twoWindowHeight, "the open popover fits the new provider shape")
check(labels().contains("76% left"), "an error does not drop the other provider's last reading")
check(descendants(panel).compactMap { $0 as? NSButton }.contains { $0.title == "Reconnect ChatGPT…" },
      "a sign-in failure immediately supplies the reconnect action")
claude.reply(.failed("Test Claude request failed."))
waitForOpenRows("both failures settle without closing the popover") { reload.isEnabled && labels().contains("Test Claude request failed.") }

clickCarton()
waitFor("the popover closes normally after an error") { !popover.isShown }
clickCarton()
waitForOpenRows("quick reopen after failure starts a new request") { codex.requests == 4 && claude.requests == 4 }
codex.reply(usage(41, reset: nextReset))
claude.reply(usage(12, reset: originalReset))
waitForOpenRows("recovery replaces both errors with the new usage windows") {
    reload.isEnabled && labels().contains("59% left") && labels().contains("88% left")
}
check(!labels().contains("Weekly"), "a removed window does not reappear after recovery")
let outside = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 80, height: 80),
                       styleMask: .borderless, backing: .buffered, defer: false)
func sendClick(to window: NSWindow, at point: NSPoint = NSPoint(x: 5, y: 5)) {
    func event(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point,
            modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, eventNumber: 1,
            clickCount: 1, pressure: 1)!
    }
    // Button tracking can enter its own event loop until release.
    app.postEvent(event(.leftMouseUp), atStart: true)
    app.sendEvent(event(.leftMouseDown))
    if let up = app.nextEvent(matching: .leftMouseUp, until: .distantPast, inMode: .default, dequeue: true) {
        app.sendEvent(up)
    }
}
sendClick(to: panel.window!)
check(popover.isShown, "clicking inside keeps the popover open")
reload.performClick(nil)
sendClick(to: outside)
waitFor("clicking another window dismisses Juice") { !popover.isShown }
codex.reply(usage(57, reset: nextReset))
claude.reply(usage(18, reset: originalReset))
waitFor("late replies settle") { reload.isEnabled && labels().contains("43% left") }
check(!popover.isShown, "late replies do not reopen the menu")
let settledRequests = codex.requests
claude.immediate = usage(18, reset: originalReset)
codex.immediate = usage(57, reset: nextReset)
clickCarton()
waitForOpenRows("opens again after outside dismissal") { reload.isEnabled }
let statusFrame = statusButton.window!.frame
delegate.handleGlobalClick(at: cartonPoint)
clickCarton()
RunLoop.main.run(until: Date().addingTimeInterval(0.15))
check(!popover.isShown && codex.requests == settledRequests + 1, "closing does not start another refresh")
clickCarton()
waitForOpenRows("third press reopens after a settled refresh") { reload.isEnabled }
delegate.handleGlobalClick(at: NSPoint(x: statusFrame.maxX + 2, y: statusFrame.midY))
waitFor("an adjacent menu-bar press still closes Juice") { !popover.isShown }
print("Juice native refresh checks passed.")
