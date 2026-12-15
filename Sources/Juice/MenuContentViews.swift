import AppKit
import JuiceCore

/// One system-font scale for the menu and connection window.
enum AppTypography {
    static let title = NSFont.systemFont(ofSize: 16, weight: .semibold)
    static let provider = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let usage = NSFont.systemFont(ofSize: 13, weight: .semibold)
    static let body = NSFont.systemFont(ofSize: 12)
}

final class MenuRule: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.19).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: 1, yRadius: 1).fill()
    }
}

/// One provider's block of content (header, windows or a message).
///
/// Why a custom view instead of NSMenuItem.attributedTitle with embedded "\n":
/// AppKit's own height calculation for multi-line attributedTitle text is unreliable —
/// it's the direct cause of the dropdown resizing oddly and leaving blank space below
/// the last item. A view we lay out ourselves has a frame we control exactly, so the
/// menu's size always matches its real content.
final class ProviderSectionView: NSView {

    static let width: CGFloat = 350
    static let horizontalInset: CGFloat = 16
    private let accent: NSColor
    private var resetLabels: [(date: Date?, field: NSTextField)] = []

    override var isFlipped: Bool { true } // y grows downward, i.e. normal reading order

    init(snapshot: ProviderSnapshot, now: Date, reconnectTitle: String? = nil,
         onReconnect: (() -> Void)? = nil, onViewUsage: (() -> Void)? = nil) {
        let sage = snapshot.name == "Claude"
        accent = NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            if sage {
                return dark ? NSColor(srgbRed: 0.65, green: 0.78, blue: 0.53, alpha: 1)
                            : NSColor(srgbRed: 0.36, green: 0.49, blue: 0.25, alpha: 1)
            }
            return dark ? NSColor(srgbRed: 0.39, green: 0.77, blue: 0.68, alpha: 1)
                        : NSColor(srgbRed: 0.12, green: 0.48, blue: 0.41, alpha: 1)
        }
        super.init(frame: NSRect(x: 0, y: 0, width: Self.width, height: 0))
        frame.size.height = build(snapshot: snapshot, now: now, reconnectTitle: reconnectTitle,
                                  onReconnect: onReconnect, onViewUsage: onViewUsage)
        updateResetLabels(now: now)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        accent.withAlphaComponent(0.065).setFill()
        bounds.fill()
        accent.setFill()
        NSBezierPath(roundedRect: NSRect(x: Self.horizontalInset, y: 13, width: 4, height: 16),
                     xRadius: 2, yRadius: 2).fill()
    }

    func updateResetLabels(now: Date) {
        for (date, field) in resetLabels {
            let text = Format.resetPhrase(date, now: now)
            field.stringValue = text
            field.toolTip = text
        }
    }

    private func build(snapshot: ProviderSnapshot, now: Date, reconnectTitle: String?,
                       onReconnect: (() -> Void)?, onViewUsage: (() -> Void)?) -> CGFloat {
        let hPad = Self.horizontalInset
        let contentWidth = Self.width - hPad * 2
        var y: CGFloat = 12

        let heading = plainLabel(snapshot.name, font: AppTypography.provider,
                                 color: .labelColor, x: hPad + 10, y: y, width: contentWidth - 126, height: 18)
        addSubview(heading)
        if case .ok = snapshot.state, let checkedAt = snapshot.fetchedAt {
            let checked = plainLabel(MenuText.checkedLabel(at: checkedAt), font: AppTypography.body,
                                     color: .secondaryLabelColor, x: hPad + contentWidth - 112, y: y + 2,
                                     width: 112, height: 18)
            checked.alignment = .right
            addSubview(checked)
        }
        y += 18 + 10

        switch snapshot.state {
        case .idle:
            addSubview(plainLabel("Checking…", font: AppTypography.body, color: .tertiaryLabelColor,
                                  x: hPad, y: y, width: contentWidth, height: 18))
            y += 18 + 7

        case .notConnected(let message), .failed(let message):
            let field = wrappingLabel(message, font: AppTypography.body, color: .labelColor,
                                      x: hPad, y: y, width: contentWidth)
            addSubview(field)
            y += field.frame.height + 5
            if let reconnectTitle, let onReconnect {
                let button = MenuActionRowView(title: reconnectTitle, width: contentWidth - (onViewUsage == nil ? 0 : 88),
                                               horizontalInset: 0, tint: .controlAccentColor, action: onReconnect)
                button.frame.origin = NSPoint(x: hPad, y: y)
                addSubview(button)
            }
            if let onViewUsage {
                let button = MenuActionRowView(title: "View usage ↗", width: 88, horizontalInset: 0,
                                               tint: .systemBrown, action: onViewUsage)
                button.frame.origin = NSPoint(x: hPad + contentWidth - 88, y: y)
                addSubview(button)
            }
            y += onReconnect != nil || onViewUsage != nil ? MenuActionRowView.height + 7 : 7

        case .ok(_, let windows, _):
            if windows.isEmpty {
                addSubview(plainLabel("No usage windows reported.", font: AppTypography.body,
                                      color: .secondaryLabelColor, x: hPad, y: y, width: contentWidth, height: 18))
                y += 18 + 8
            }
            for (index, window) in (snapshot.displayedWindows ?? windows).enumerated() {
                y = addWindowRow(window, top: y, hPad: hPad, contentWidth: contentWidth)
                y += (index < windows.count - 1) ? 12 : 11
            }
        }

        return y
    }

    private func addWindowRow(_ window: Window, top: CGFloat, hPad: CGFloat, contentWidth: CGFloat) -> CGFloat {
        var y = top
        let tint = color(for: Severity.forUsed(window.usedPercent))
        let nameWidth = contentWidth * 0.58
        let percentWidth = contentWidth - nameWidth

        addSubview(plainLabel(window.label, font: AppTypography.body, color: .labelColor,
                              x: hPad, y: y + 1, width: nameWidth, height: 18))

        let percentField = plainLabel(Format.usageLabel(usedPercent: window.usedPercent),
                                      font: AppTypography.usage, color: Severity.forUsed(window.usedPercent) == .calm ? .labelColor : tint,
                                      x: hPad + nameWidth, y: y, width: percentWidth, height: 19)
        percentField.alignment = .right
        addSubview(percentField)
        y += 22

        let bar = ProgressBarView(percent: window.usedPercent, color: tint)
        bar.frame = NSRect(x: hPad, y: y, width: contentWidth, height: 5)
        addSubview(bar)
        y += 5 + 5

        let resetLabel = plainLabel("", font: AppTypography.body, color: .secondaryLabelColor,
                                    x: hPad, y: y, width: contentWidth, height: 18)
        resetLabels.append((window.resetsAt, resetLabel))
        addSubview(resetLabel)
        y += 18

        return y
    }

    private func color(for severity: Severity) -> NSColor {
        switch severity {
        case .calm: return accent
        case .warning: return .systemOrange
        case .critical: return .systemRed
        }
    }

    private func plainLabel(_ text: String, font: NSFont, color: NSColor,
                            x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = font
        field.textColor = color
        field.lineBreakMode = .byTruncatingTail
        field.frame = NSRect(x: x, y: y, width: width, height: height)
        return field
    }

    /// Height is computed from the actual text metrics rather than left to `sizeToFit`,
    /// which needs Auto Layout constraints to behave — we're doing plain frame layout here.
    private func wrappingLabel(_ text: String, font: NSFont, color: NSColor,
                               x: CGFloat, y: CGFloat, width: CGFloat) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: text)
        field.font = font
        field.textColor = color
        let bounding = (text as NSString).boundingRect(
            with: NSSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font])
        field.frame = NSRect(x: x, y: y, width: width, height: ceil(bounding.height) + 2)
        return field
    }
}

/// The fixed-height top strip shows the carton and the manual refresh action.
final class MenuHeaderView: NSView {
    static let height: CGFloat = 38
    private let refreshStatus = NSTextField(labelWithString: "Refreshing…")
    private let reloadButton: MenuReloadButton
    private let carton = NSImageView()

    init(remainingPercent: Double? = nil, action: @escaping () -> Void) {
        self.reloadButton = MenuReloadButton(action: action)
        super.init(frame: NSRect(x: 0, y: 0, width: ProviderSectionView.width, height: Self.height))

        carton.image = CartonIcon.image(remainingPercent: remainingPercent, size: 18)
        carton.contentTintColor = .labelColor
        carton.frame = NSRect(x: ProviderSectionView.horizontalInset, y: 10, width: 18, height: 18)
        addSubview(carton)

        let title = NSTextField(labelWithString: "Juice")
        title.font = AppTypography.title
        title.textColor = NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? NSColor(srgbRed: 0.96, green: 0.70, blue: 0.79, alpha: 1)
                : NSColor(srgbRed: 0.55, green: 0.20, blue: 0.37, alpha: 1)
        }
        title.frame = NSRect(x: 36, y: 8, width: 120, height: 22)
        addSubview(title)

        reloadButton.frame = NSRect(x: ProviderSectionView.width - 42, y: 5, width: 28, height: 28)
        addSubview(reloadButton)

        refreshStatus.font = AppTypography.body
        refreshStatus.textColor = .secondaryLabelColor
        refreshStatus.alignment = .right
        refreshStatus.frame = NSRect(x: ProviderSectionView.width - 162, y: 10, width: 114, height: 18)
        refreshStatus.isHidden = true
        addSubview(refreshStatus)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func setRemainingPercent(_ percent: Double?) {
        carton.image = CartonIcon.image(remainingPercent: percent)
    }

    func setRefreshing(_ refreshing: Bool) {
        refreshStatus.isHidden = !refreshing
        reloadButton.setEnabled(!refreshing)
    }
}

/// Borderless icon controls do not receive AppKit's ordinary menu-item selection style,
/// so this view supplies the same concise hover feedback as the action rows below.
final class MenuReloadButton: NSView {
    private let action: () -> Void
    private let button: NSButton
    private let hoverHighlight = NSView()
    private var hoverTrackingArea: NSTrackingArea?

    init(action: @escaping () -> Void) {
        self.action = action
        self.button = NSButton(title: "", target: nil, action: nil)
        super.init(frame: .zero)

        hoverHighlight.wantsLayer = true
        hoverHighlight.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
        hoverHighlight.layer?.cornerRadius = 5
        hoverHighlight.alphaValue = 0
        addSubview(hoverHighlight)

        button.target = self
        button.action = #selector(activate)
        button.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Refresh usage")
        button.contentTintColor = .controlAccentColor
        button.isBordered = false
        button.focusRingType = .none
        button.toolTip = "Refresh usage"
        button.frame = NSRect(x: 2, y: 2, width: 24, height: 24)
        addSubview(button)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        hoverHighlight.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let trackingArea = NSTrackingArea(rect: bounds,
                                          options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                          owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
    }

    override func mouseEntered(with event: NSEvent) { setHoverHighlight(true) }
    override func mouseExited(with event: NSEvent) { setHoverHighlight(false) }

    func setEnabled(_ enabled: Bool) {
        button.isEnabled = enabled
        button.contentTintColor = enabled ? .controlAccentColor : .secondaryLabelColor
    }

    private func setHoverHighlight(_ highlighted: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            hoverHighlight.animator().alphaValue = highlighted ? 1 : 0
        }
    }

    @objc private func activate() { action() }
}

/// A compact, custom footer row. AppKit draws an NSMenuItem checkmark on the left; this
/// puts Launch at Login's tick on the right where the eye expects a setting's state.
final class MenuActionRowView: NSView {
    static let height: CGFloat = 26

    private let action: () -> Void
    private let checkmark: NSTextField
    private let hoverHighlight = NSView()
    private var hoverTrackingArea: NSTrackingArea?
    var isChecked: Bool {
        didSet { checkmark.isHidden = !isChecked }
    }

    init(title: String, width: CGFloat = ProviderSectionView.width, horizontalInset: CGFloat = 14,
         tint: NSColor = .labelColor,
         isChecked: Bool = false, action: @escaping () -> Void) {
        self.action = action
        self.isChecked = isChecked
        self.checkmark = NSTextField(labelWithString: "✓")
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: Self.height))

        hoverHighlight.wantsLayer = true
        hoverHighlight.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.16).cgColor
        hoverHighlight.layer?.cornerRadius = 4
        hoverHighlight.alphaValue = 0
        hoverHighlight.frame = bounds
        addSubview(hoverHighlight)

        let button = NSButton(title: title, target: self, action: #selector(activate))
        button.frame = NSRect(x: horizontalInset, y: 0, width: width - horizontalInset, height: Self.height)
        button.isBordered = false
        button.focusRingType = .none
        button.alignment = .left
        button.font = AppTypography.body
        button.contentTintColor = tint
        addSubview(button)

        checkmark.font = AppTypography.body
        checkmark.textColor = .secondaryLabelColor
        checkmark.alignment = .right
        checkmark.frame = NSRect(x: width - horizontalInset - 12, y: 5, width: 12, height: 16)
        checkmark.isHidden = !isChecked
        addSubview(checkmark)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        hoverHighlight.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverTrackingArea { removeTrackingArea(hoverTrackingArea) }
        let trackingArea = NSTrackingArea(rect: bounds,
                                          options: [.activeAlways, .mouseEnteredAndExited, .inVisibleRect],
                                          owner: self, userInfo: nil)
        addTrackingArea(trackingArea)
        hoverTrackingArea = trackingArea
    }

    override func mouseEntered(with event: NSEvent) { setHoverHighlight(true) }
    override func mouseExited(with event: NSEvent) { setHoverHighlight(false) }

    private func setHoverHighlight(_ highlighted: Bool) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            hoverHighlight.animator().alphaValue = highlighted ? 1 : 0
        }
    }

    @objc private func activate() { action() }
}

/// A drawn, rounded progress track. Crisper at any scale than a row of unicode block
/// characters, and immune to the font-metric drift that made the old bars uneven.
final class ProgressBarView: NSView {
    private let percent: Double
    private let tint: NSColor

    init(percent: Double, color: NSColor) {
        self.percent = percent
        self.tint = color
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        tint.withAlphaComponent(0.18).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()

        let clamped = min(max(percent, 0), 100)
        guard clamped > 0 else { return }
        let width = max(bounds.height, bounds.width * CGFloat(clamped / 100))
        let fillRect = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        tint.setFill()
        NSBezierPath(roundedRect: fillRect, xRadius: radius, yRadius: radius).fill()
    }
}
