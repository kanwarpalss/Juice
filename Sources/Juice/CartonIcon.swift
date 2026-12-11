import AppKit

/// Vector artwork stays sharp at 1x/2x. The status image is black + clear only,
/// allowing AppKit to tint it in light, dark and selected menu-bar appearances.
enum CartonIcon {
    static func image(remainingPercent: Double? = nil, size: CGFloat = 18) -> NSImage {
        let image = NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let transform = NSAffineTransform()
            transform.scaleX(by: rect.width / 18, yBy: rect.height / 18)
            transform.concat()
            NSColor.black.setStroke()
            NSColor.black.setFill()
            shell().stroke()
            roof().stroke()
            straw().stroke()
            if let percent = remainingPercent, percent.isFinite {
                let fraction = min(max(percent, 0), 100) / 100
                if fraction > 0 {
                    let height = max(0.35, 8.1 * fraction)
                    let liquid = NSBezierPath(roundedRect: NSRect(x: 5.3, y: 3, width: 7.4, height: height),
                                              xRadius: 0.65, yRadius: min(0.65, height / 2))
                    liquid.fill()
                }
            } else {
                let mark = "?" as NSString
                mark.draw(at: NSPoint(x: 6.7, y: 4), withAttributes: [
                    .font: NSFont.systemFont(ofSize: 8, weight: .semibold), .foregroundColor: NSColor.black])
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Juice carton"
        return image
    }

    private static func shell() -> NSBezierPath {
        let path = NSBezierPath(roundedRect: NSRect(x: 3.7, y: 1.5, width: 10.6, height: 11.4),
                                xRadius: 1.45, yRadius: 1.45)
        path.lineWidth = 1.25
        return path
    }

    private static func roof() -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 3.9, y: 12.5))
        path.line(to: NSPoint(x: 7, y: 15.2))
        path.line(to: NSPoint(x: 10.8, y: 15.2))
        path.line(to: NSPoint(x: 14.1, y: 12.5))
        path.lineWidth = 1.25
        path.lineJoinStyle = .round
        return path
    }

    private static func straw() -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: 10.1, y: 14))
        path.line(to: NSPoint(x: 12, y: 17))
        path.line(to: NSPoint(x: 15.2, y: 17))
        path.lineWidth = 1.3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        return path
    }

    /// The Finder/connection mascot has a warm carton, visible juice and a tiny grin.
    /// The menu bar deliberately uses the simpler template version above.
    static func artwork(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            let transform = NSAffineTransform()
            transform.scaleX(by: rect.width / 18, yBy: rect.height / 18)
            transform.concat()
            let background = NSBezierPath(roundedRect: NSRect(x: 0.6, y: 0.6, width: 16.8, height: 16.8),
                                          xRadius: 3.7, yRadius: 3.7)
            NSGradient(starting: NSColor(srgbRed: 1, green: 0.79, blue: 0.25, alpha: 1),
                       ending: NSColor(srgbRed: 1, green: 0.43, blue: 0.22, alpha: 1))!.draw(in: background, angle: -60)
            let body = shell()
            NSColor(srgbRed: 1, green: 0.97, blue: 0.86, alpha: 1).setFill()
            body.fill()
            let top = roof()
            top.close()
            NSColor(srgbRed: 1, green: 0.87, blue: 0.55, alpha: 1).setFill()
            top.fill()
            let ink = NSColor(srgbRed: 0.27, green: 0.15, blue: 0.12, alpha: 1)
            ink.setStroke()
            body.stroke()
            roof().stroke()
            straw().stroke()
            let juice = NSBezierPath(roundedRect: NSRect(x: 5.1, y: 2.9, width: 7.8, height: 6.3),
                                     xRadius: 0.9, yRadius: 0.9)
            NSColor(srgbRed: 1, green: 0.55, blue: 0.14, alpha: 1).setFill()
            juice.fill()
            ink.setFill()
            for x: CGFloat in [7, 10.2] {
                NSBezierPath(ovalIn: NSRect(x: x, y: 6.6, width: 0.75, height: 1)).fill()
            }
            let smile = NSBezierPath()
            smile.move(to: NSPoint(x: 7.7, y: 5.5))
            smile.curve(to: NSPoint(x: 10.1, y: 5.5), controlPoint1: NSPoint(x: 8.3, y: 4.6),
                        controlPoint2: NSPoint(x: 9.5, y: 4.6))
            smile.lineWidth = 0.65
            smile.lineCapStyle = .round
            smile.stroke()
            return true
        }
    }
}
