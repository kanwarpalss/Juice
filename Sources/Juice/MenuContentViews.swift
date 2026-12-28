import AppKit
import JuiceCore

/// One system-font scale for the menu and connection window.
enum AppTypography {
    static let title = NSFont.systemFont(ofSize: 16, weight: .semibold)
    static let provider = NSFont.systemFont(ofSize: 14, weight: .semibold)
    static let usage = NSFont.monospacedDigitSystemFont(ofSize: 23, weight: .bold)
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

    // The native check and swift run are unbundled. Installed builds use signed resources.
    private static let logos: [String: NSImage] = {
        let root = Bundle.main.bundleURL.pathExtension == "app"
            ? Bundle.main.bundleURL.appendingPathComponent("Contents/Resources")
            : URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .deletingLastPathComponent().deletingLastPathComponent()
        var images: [String: NSImage] = [:]
        for name in SessionJuice.providerOrder {
            let path = root.appendingPathComponent("Artwork/\(name).svg")
            guard let image = NSImage(contentsOf: path) else {
                NSLog("Juice could not load the %@ logo", name)
                continue
            }
            image.size = NSSize(width: 18, height: 18)
            image.isTemplate = name == "ChatGPT"
            images[name] = image
        }
        return images
    }()

    static let width: CGFloat = 488
    static let horizontalInset: CGFloat = 16
    private let accent: NSColor
    private var rows: [(window: Window, field: NSTextField, bar: ProgressBarView)] = []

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
        for row in rows {
            let rect = NSRect(x: Self.horizontalInset, y: row.bar.frame.minY - 10,
                              width: Self.width - 2 * Self.horizontalInset, height: 68).insetBy(dx: 0.5, dy: 0.5)
            let card = NSBezierPath(roundedRect: rect, xRadius: 10, yRadius: 10)
            accent.withAlphaComponent(0.035).setFill()
            card.fill()
            NSColor.labelColor.withAlphaComponent(0.15).setStroke()
            card.stroke()
        }
    }

    func updateResetLabels(now: Date) {
        for (window, field, bar) in rows {
            bar.updateTime(now: now)
            let text = Format.resetPhrase(for: window, now: now)
            let label = NSMutableAttributedString(string: text, attributes: [
                .font: AppTypography.body, .foregroundColor: NSColor.secondaryLabelColor
            ])
            let prefix = "Resets in "
            if text.hasPrefix(prefix) {
                let start = text.index(text.startIndex, offsetBy: prefix.count)
                let end = text.range(of: " [")?.lowerBound ?? text.endIndex
                label.addAttribute(.font, value: NSFont.boldSystemFont(ofSize: AppTypography.body.pointSize),
                                   range: NSRange(start..<end, in: text))
            }
            field.attributedStringValue = label
            field.toolTip = text
        }
    }

    private func build(snapshot: ProviderSnapshot, now: Date, reconnectTitle: String?,
                       onReconnect: (() -> Void)?, onViewUsage: (() -> Void)?) -> CGFloat {
        let hPad = Self.horizontalInset
        let contentWidth = Self.width - hPad * 2
        var y: CGFloat = 12

        let icon = NSImageView(frame: NSRect(x: hPad, y: y, width: 18, height: 18))
        icon.image = Self.logos[snapshot.name]
        if snapshot.name == "ChatGPT" { icon.contentTintColor = .labelColor }
        addSubview(icon)
        let heading = plainLabel(snapshot.name, font: AppTypography.provider,
                                 color: .labelColor, x: hPad + 23, y: y, width: contentWidth - 139, height: 18)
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
                y += (index < windows.count - 1) ? 8 : 12
            }
        }

        return y
    }

    private func addWindowRow(_ window: Window, top: CGFloat, hPad: CGFloat, contentWidth: CGFloat) -> CGFloat {
        let severity = Severity.forUsed(window.usedPercent)
        let tint = color(for: severity)
        let left = hPad + 11
        let barX = hPad + 137
        let barWidth = contentWidth - 150
        let name = plainLabel(window.label, font: .systemFont(ofSize: 12, weight: .medium),
                              color: .labelColor, x: left, y: top + 10, width: 121, height: 18)
        name.toolTip = window.label
        addSubview(name)
        let value = Format.leftLabel(window)
        let amount = plainLabel(value, font: AppTypography.usage,
                                color: .labelColor, x: left, y: top + 27, width: 123, height: 32)
        let styled = NSMutableAttributedString(string: value, attributes: [
            .font: AppTypography.usage, .foregroundColor: severity == .calm ? NSColor.labelColor : tint
        ])
        if let suffix = value.firstIndex(of: " ") {
            styled.addAttributes([.font: AppTypography.body, .foregroundColor: NSColor.secondaryLabelColor],
                                 range: NSRange(suffix..., in: value))
        }
        amount.attributedStringValue = styled
        addSubview(amount)
        let bar = ProgressBarView(window: window, color: tint)
        bar.frame = NSRect(x: barX, y: top + 10, width: barWidth, height: 25)
        addSubview(bar)
        let reset = plainLabel("", font: AppTypography.body, color: .secondaryLabelColor,
                               x: barX - 2, y: top + 40, width: barWidth + 4, height: 19)
        rows.append((window, reset, bar))
        addSubview(reset)
        return top + 68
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
        title.frame = NSRect(x: 36, y: 8, width: ceil(title.fittingSize.width), height: 22)
        addSubview(title)

        let legend = NSTextField(labelWithString: MenuText.paceLegend)
        legend.font = AppTypography.body
        legend.textColor = .secondaryLabelColor
        // Keep the title and legend together; fixed title slots create visible gaps.
        legend.frame = NSRect(x: title.frame.maxX + 8, y: 10,
                              width: ceil(legend.fittingSize.width), height: 18)
        addSubview(legend)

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
    private let quota: Window
    private let tint: NSColor
    private(set) var timeLeft: Double?

    init(window: Window, color: NSColor) {
        quota = window
        tint = color
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.progressIndicator)
    }
    required init?(coder: NSCoder) { fatalError("not used") }

    func updateTime(now: Date) {
        timeLeft = Format.timeLeftPercent(quota, now: now)
        toolTip = MenuText.paceDetail(quota, now: now)
        setAccessibilityLabel(quota.label)
        setAccessibilityValue(toolTip)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let track = bounds.insetBy(dx: 0, dy: 3)
        let outline = NSBezierPath(roundedRect: track, xRadius: 5, yRadius: 5)
        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        tint.withAlphaComponent(0.06).setFill()
        track.fill()
        let edge = track.width * min(100, quota.remainingPercent) / 100
        let stripes = NSBezierPath()
        for x in stride(from: -track.height, to: track.width, by: 5) {
            stripes.move(to: NSPoint(x: x, y: track.minY))
            stripes.line(to: NSPoint(x: x + track.height, y: track.maxY))
        }
        NSGraphicsContext.saveGraphicsState()
        NSRect(x: edge, y: track.minY, width: track.width - edge, height: track.height).clip()
        tint.withAlphaComponent(0.36).setStroke()
        stripes.stroke()
        NSGraphicsContext.restoreGraphicsState()
        tint.withAlphaComponent(0.68).setFill()
        NSRect(x: 0, y: track.minY, width: edge, height: track.height).fill()
        NSGraphicsContext.restoreGraphicsState()

        guard let timeLeft else { return }
        let x = max(1, min(bounds.width - 1, (bounds.width * timeLeft / 100).rounded()))
        let mark = NSRect(x: x - 1, y: 1, width: 2, height: bounds.height - 2)
        NSColor.windowBackgroundColor.setFill()
        NSBezierPath(roundedRect: mark.insetBy(dx: -1.5, dy: -1), xRadius: 2, yRadius: 2).fill()
        NSColor.labelColor.setFill()
        NSBezierPath(roundedRect: mark, xRadius: 1, yRadius: 1).fill()
    }
}
