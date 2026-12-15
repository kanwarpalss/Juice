import AppKit
import JuiceCore
import ServiceManagement

let options = Array(CommandLine.arguments.dropFirst())
if options == ["--enable-login"] || options == ["--login-status"] {
    let login = SMAppService.mainApp
    if options == ["--enable-login"], login.status == .notRegistered || login.status == .notFound {
        do { try login.register() }
        catch {
            print("Could not register Juice at login: \(error.localizedDescription)")
            exit(1)
        }
    }
    switch login.status {
    case .enabled: print("Launch at Login enabled")
    case .requiresApproval: print("Allow Juice in System Settings → General → Login Items.")
    case .notRegistered: print("Launch at Login off")
    default: print("Launch at Login unavailable")
    }
    exit(login.status == .enabled ? 0 : 1)
}

if options == ["--authorize-claude"] {
    guard case .token = Keychain.read(account: Keychain.anthropicAccount, interactive: true) else {
        print("Juice could not access the saved Claude sign-in.")
        exit(1)
    }
    print("Claude sign-in accessible for this request.")
    exit(0)
}

// Receive only from a pipe. Never overwrite an existing sign-in or echo input.
if options == ["--import-claude"] {
    guard isatty(STDIN_FILENO) == 0,
          let bytes = try? FileHandle.standardInput.readToEnd(),
          let raw = String(data: bytes, encoding: .utf8) else {
        print("Missing Claude sign-in on standard input.")
        exit(1)
    }
    let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard value.hasPrefix("sk-ant-oat"), value.count > 20,
          value.utf8.allSatisfy({ (33...126).contains($0) }),
          Keychain.write(account: Keychain.anthropicAccount, value: value, addOnly: true) else {
        print("Claude import refused. Check the input or existing Keychain entry.")
        exit(1)
    }
    print("Claude sign-in added to Juice.")
    exit(0)
}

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
