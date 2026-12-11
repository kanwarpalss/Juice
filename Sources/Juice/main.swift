import AppKit
import JuiceCore

// `Juice --dump` prints exactly what the menu would show, then exits.
// Useful for checking things without hunting for the carton in the menu bar,
// and it renders from the same MenuText source as the real menu. (ARCH-04)
if CommandLine.arguments.contains("--dump") {
    Diagnostics.dumpAndExit()
}

// Render a template icon (--icon) or the colourful Finder artwork (--app-icon).
for flag in ["--icon", "--app-icon"] {
    if let index = CommandLine.arguments.firstIndex(of: flag) {
        let args = Array(CommandLine.arguments.dropFirst(index + 1))
        guard let path = args.first, (1...3).contains(args.count),
              let size = args.count > 1 ? Int(args[1]) : 256, (1...2048).contains(size) else {
            print("Usage: Juice \(flag) <path.png> [size 1...2048] [remaining 0...100|unknown]")
            exit(2)
        }
        var remaining: Double?
        if args.count > 2, args[2] != "unknown" {
            guard let value = Double(args[2]), value.isFinite, (0...100).contains(value) else {
                print("Remaining allowance must be 0...100 or unknown.")
                exit(2)
            }
            remaining = value
        }
        Diagnostics.writeIcon(to: path, size: size, remainingPercent: remaining, artwork: flag == "--app-icon")
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Menu-bar only: no Dock icon, no app menu. (Also set via LSUIElement in Info.plist.)
app.setActivationPolicy(.accessory)
app.run()
