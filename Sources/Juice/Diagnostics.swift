import AppKit
import JuiceCore

/// Command-line escape hatches. Not part of the UI, but they make the app
/// checkable without squinting at a menu bar.
enum Diagnostics {

    /// Polls every provider once and prints the exact menu contents.
    static func dumpAndExit() -> Never {
        let providers: [UsageProvider] = [OpenAIProvider(), AnthropicProvider()]
        var snapshots: [ProviderSnapshot] = []
        let group = DispatchGroup()
        let lock = NSLock()

        for provider in providers {
            group.enter()
            provider.fetch { state in
                lock.lock()
                snapshots.append(ProviderSnapshot(name: provider.name, state: state, fetchedAt: Date()))
                lock.unlock()
                group.leave()
            }
        }

        if group.wait(timeout: .now() + 30) == .timedOut {
            print("Timed out waiting for providers.")
            exit(1)
        }

        // Keep provider order stable regardless of which response landed first.
        let order = providers.map(\.name)
        snapshots.sort { (order.firstIndex(of: $0.name) ?? 0) < (order.firstIndex(of: $1.name) ?? 0) }

        let now = Date()
        print("")
        print(SessionJuice.summarize(snapshots, now: now).tooltip)
        print("  " + String(repeating: "─", count: 52))
        for snapshot in snapshots {
            let section = MenuText.section(for: snapshot, now: now)
            print("  \(section.header)")
            for row in section.rows {
                print("  \(row.primary)")
                if let secondary = row.secondary { print("  \(secondary)") }
            }
            print("  " + String(repeating: "─", count: 52))
        }
        print("  Updated \(Format.relativeAge(now, now: now))")
        print("")

        // Exit non-zero if nothing at all could be read, so scripts can gate on it.
        let anyData = snapshots.contains { $0.worstUsedPercent != nil }
        exit(anyData ? 0 : 1)
    }

    /// Writes explicit pixel dimensions so every ICNS representation is exact.
    static func writeIcon(to path: String, size: Int, remainingPercent: Double?, artwork: Bool) {
        guard (1...2048).contains(size),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            print("Could not create icon bitmap.")
            exit(2)
        }
        let image = artwork ? CartonIcon.artwork(size: CGFloat(size))
            : CartonIcon.image(remainingPercent: remainingPercent, size: CGFloat(size))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            print("Could not encode icon.")
            exit(1)
        }
        do { try data.write(to: URL(fileURLWithPath: path)) }
        catch { print("Could not write icon: \(error.localizedDescription)"); exit(1) }
    }
}
