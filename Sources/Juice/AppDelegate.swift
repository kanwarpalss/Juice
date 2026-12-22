import AppKit
import ServiceManagement
import JuiceCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {

    private(set) var statusItem: NSStatusItem!
    let popover = NSPopover()
    private let panel = NSView()
    private var providerViews: [String: ProviderSectionView] = [:]
    private var refreshTimer: Timer?
    private var countdownTimer: Timer?
    private var iconTimer: Timer?
    private var connectWindow: ConnectWindowController?

    private let providers: [UsageProvider]
    private var snapshots: [String: ProviderSnapshot] = [:]
    private var isRefreshing = false
    private weak var menuHeader: MenuHeaderView?
    private weak var launchAtLoginRow: MenuActionRowView?

    /// Background poll interval. Each Claude poll costs ~1 Haiku token, so we stay gentle.
    private let pollInterval: TimeInterval = 300
    private var clickMonitors: [Any] = []

    init(providers: [UsageProvider] = menuProviders()) {
        self.providers = providers
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenuForTextEditing()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = CartonIcon.image()
        statusItem.button?.imagePosition = .imageOnly // no reserved space for a title we never set
        statusItem.button?.toolTip = "Juice — AI usage at a glance"
        statusItem.button?.target = self
        statusItem.button?.action = #selector(togglePopover(_:))
        statusItem.button?.sendAction(on: .leftMouseDown)

        for provider in providers {
            snapshots[provider.name] = ProviderSnapshot(name: provider.name, state: .idle, fetchedAt: nil)
        }

        configurePopover()

        updateStatusTitle()
        iconTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            self?.updateStatusTitle() // Expired/stale data becomes unknown even with the menu closed.
        }
        performRefresh()
        refreshTimer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            self?.performRefresh()
        }
    }

    /// Menu-bar-only apps have no visible menu bar of their own, so without this, macOS
    /// has nowhere to register ⌘C / ⌘V / ⌘A — they silently do nothing in the Connect
    /// Claude field. The menu itself is never shown; it exists purely so AppKit can route
    /// these key equivalents to whatever text field is focused.
    private func installMainMenuForTextEditing() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        mainMenu.addItem(appItem)
        let appMenu = NSMenu()
        appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit Juice", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let editItem = NSMenuItem()
        mainMenu.addItem(editItem)
        let editMenu = NSMenu(title: "Edit")
        editItem.submenu = editMenu
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")

        NSApp.mainMenu = mainMenu
    }

    @objc private func togglePopover(_ sender: NSButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    func popoverWillShow(_ notification: Notification) {
        updateResetLabels()
        countdownTimer?.invalidate()
        countdownTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            self?.updateResetLabels()
        }
        performRefresh()
    }

    // The system menu bar can report the same press to the outside monitor
    // and the status button. Only the button may toggle over its hit area.
    func handleGlobalClick(at point: NSPoint) {
        if statusItem.button?.window?.frame.contains(point) == true { return }
        if panel.window?.frame.contains(point) == true { return }
        popover.performClose(nil)
    }

    private func screenPoint(for event: NSEvent) -> NSPoint {
        if let cg = event.cgEvent, let primary = NSScreen.screens.first {
            let location = cg.location
            return NSPoint(x: location.x, y: primary.frame.maxY - location.y)
        }
        return NSEvent.mouseLocation
    }

    func popoverDidShow(_ notification: Notification) {
        // An accessory popover can open while another application stays active.
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            guard let self else { return }
            self.handleGlobalClick(at: self.screenPoint(for: event))
        }) {
            clickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks.union(.keyDown), handler: { [weak self] event in
            guard let self else { return event }
            if event.type == .keyDown {
                guard event.keyCode == 53 else { return event }
                self.popover.performClose(nil)
                return nil
            }
            if let window = event.window {
                if window !== self.statusItem.button?.window && window !== self.panel.window {
                    self.popover.performClose(nil)
                }
            } else {
                self.handleGlobalClick(at: self.screenPoint(for: event))
            }
            return event
        }) {
            clickMonitors.append(local)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        clickMonitors.forEach(NSEvent.removeMonitor)
        clickMonitors.removeAll()
        countdownTimer?.invalidate()
        countdownTimer = nil
    }

    private func updateResetLabels() {
        let now = Date()
        for view in providerViews.values {
            view.updateResetLabels(now: now)
        }
        updateStatusTitle()
    }

    // MARK: - Polling

    private func performRefresh() {
        guard !isRefreshing else { return }
        isRefreshing = true
        menuHeader?.setRefreshing(true)

        let group = DispatchGroup()
        for provider in providers {
            let name = provider.name
            group.enter()
            provider.fetch { [weak self] state in
                let snapshot = ProviderSnapshot(name: name, state: state, fetchedAt: Date())
                DispatchQueue.main.async {
                    defer { group.leave() }
                    guard let self else { return }
                    self.snapshots[name] = snapshot
                    self.updateProviderView(snapshot)
                    self.layoutPanel()
                    self.updateStatusTitle()
                }
            }
        }
        group.notify(queue: .main) { [weak self] in
            guard let self else { return }
            self.isRefreshing = false
            self.menuHeader?.setRefreshing(false)
        }
    }

    /// The carton and tooltip share the exact same five-hour summary.
    private func updateStatusTitle() {
        let ordered = providers.compactMap { snapshots[$0.name] }
        let juice = SessionJuice.summarize(ordered)
        statusItem.button?.image = CartonIcon.image(remainingPercent: juice.remainingPercent)
        statusItem.button?.toolTip = juice.tooltip + "\n\n" + MenuText.tooltip(ordered)
        statusItem.button?.setAccessibilityLabel(juice.tooltip)
        menuHeader?.setRemainingPercent(juice.remainingPercent)
    }

    // MARK: - Menu

    private func configurePopover() {
        let controller = NSViewController()
        controller.view = panel
        popover.contentViewController = controller
        // Own dismissal so AppKit cannot close on mouse-down and toggle back on mouse-up.
        popover.behavior = .applicationDefined
        popover.animates = false
        popover.delegate = self

        let header = MenuHeaderView(remainingPercent: SessionJuice.summarize(Array(snapshots.values)).remainingPercent) { [weak self] in
            self?.performRefresh()
        }
        menuHeader = header
        panel.addSubview(header)
        addSeparator()

        for provider in providers {
            let snapshot = snapshots[provider.name] ?? ProviderSnapshot(name: provider.name, state: .idle, fetchedAt: nil)
            updateProviderView(snapshot)
            addSeparator()
        }

        let loginRow = MenuActionRowView(title: "Launch at Login",
                                         isChecked: SMAppService.mainApp.status == .enabled) { [weak self] in
            self?.toggleLaunchAtLogin()
        }
        launchAtLoginRow = loginRow
        panel.addSubview(loginRow)

        let quitRow = MenuActionRowView(title: "Quit Juice") {
            NSApp.terminate(nil)
        }
        panel.addSubview(quitRow)
        layoutPanel()
    }

    private func updateProviderView(_ snapshot: ProviderSnapshot) {
        let reconnect = reconnectAction(for: snapshot)
        let viewUsage: (() -> Void)? = snapshot.name == "Claude" ? { [weak self] in
            self?.popover.performClose(nil)
            NSWorkspace.shared.open(URL(string: "https://claude.ai/settings/usage")!)
        } : nil
        let view = ProviderSectionView(snapshot: snapshot, now: Date(), reconnectTitle: reconnect?.title,
                                       onReconnect: reconnect?.action, onViewUsage: viewUsage)
        if let previous = providerViews.updateValue(view, forKey: snapshot.name) {
            panel.replaceSubview(previous, with: view)
        } else {
            panel.addSubview(view)
        }
    }

    private func addSeparator() {
        let inset = ProviderSectionView.horizontalInset
        let separator = MenuRule(frame: NSRect(x: inset, y: 0, width: ProviderSectionView.width - 2 * inset, height: 2))
        panel.addSubview(separator)
    }

    private func layoutPanel() {
        let padding: CGFloat = 5
        let height = panel.subviews.reduce(2 * padding) { $0 + $1.frame.height }
        var top = height - padding
        for view in panel.subviews {
            top -= view.frame.height
            view.frame.origin.y = top
        }
        popover.contentSize = NSSize(width: ProviderSectionView.width, height: height)
    }

    private func reconnectAction(for snapshot: ProviderSnapshot) -> (title: String, action: () -> Void)? {
        guard case .notConnected(let reason) = snapshot.state else { return nil }
        switch snapshot.name {
        case "Claude":
            if reason == AnthropicProvider.blockedMessage {
                return ("Allow Claude…", { [weak self] in self?.authorizeClaude() })
            }
            return ("Reconnect Claude…", { [weak self] in self?.showConnect() })
        case "ChatGPT":
            return ("Reconnect ChatGPT…", { [weak self] in self?.reconnectChatGPT() })
        default:
            return nil
        }
    }

    // MARK: - Actions

    private var authorizingClaude = false

    private func authorizeClaude() {
        popover.performClose(nil)
        guard !authorizingClaude else { return }
        authorizingClaude = true
        DispatchQueue.global(qos: .userInitiated).async {
            let allowed = AnthropicProvider.authorize()
            DispatchQueue.main.async { [weak self] in
                self?.authorizingClaude = false
                if allowed {
                    self?.performRefresh()
                } else {
                    let alert = NSAlert()
                    alert.messageText = "Claude access is still blocked"
                    alert.informativeText = "Unlock your Mac and choose Always Allow for JuiceClaude to enable automatic checks."
                    NSApp.activate(ignoringOtherApps: true)
                    alert.runModal()
                }
            }
        }
    }

    @objc private func showConnect() {
        popover.performClose(nil)
        if connectWindow == nil {
            connectWindow = ConnectWindowController { [weak self] in
                self?.performRefresh()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        connectWindow?.showWindow(nil)
        connectWindow?.window?.makeKeyAndOrderFront(nil)
    }

    private func reconnectChatGPT() {
        popover.performClose(nil)
        if let chatGPT = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.openai.chat") {
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.openApplication(at: chatGPT, configuration: configuration) { _, error in
                if let error { self.showChatGPTReconnectHelp(error.localizedDescription) }
            }
        } else {
            showChatGPTReconnectHelp(nil)
        }
    }

    private func showChatGPTReconnectHelp(_ detail: String?) {
        let alert = NSAlert()
        alert.messageText = "Reconnect ChatGPT"
        alert.informativeText = "Open the ChatGPT or Codex app and sign in. Juice will use that refreshed connection the next time it checks usage."
            + (detail.map { "\n\n\($0)" } ?? "")
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            // Never fail silently. (DEBUG-01)
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at Login"
            alert.informativeText = "\(error.localizedDescription)\n\nThis usually means Juice.app isn't in /Applications yet."
            alert.alertStyle = .warning
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
        launchAtLoginRow?.isChecked = SMAppService.mainApp.status == .enabled
    }
}
