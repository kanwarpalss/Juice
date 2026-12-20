import Foundation
import JuiceCore

/// Anything Juice can poll.
protocol UsageProvider {
    var name: String { get }
    func fetch(completion: @escaping (ProviderState) -> Void)
}

func menuProviders() -> [UsageProvider] { [AnthropicProvider(), OpenAIProvider()] }

// MARK: - Claude

/// JuiceClaude owns the Keychain read and the one-token usage request.
final class AnthropicProvider: UsageProvider {
    let name = "Claude"
    static let blockedMessage = "Unlock your Mac or allow JuiceClaude to read the saved sign-in."

    private static func run(_ action: String) -> (Int32, Data) {
        let bundle = Bundle.main.bundleURL
        let app = bundle.pathExtension == "app" ? bundle : URL(fileURLWithPath: "/Applications/Juice.app")
        let process = Process()
        process.executableURL = app.appendingPathComponent("Contents/Helpers/JuiceClaude")
        process.arguments = [action]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do { try process.run() } catch { return (-1, Data()) }
        if finished.wait(timeout: action == "authorize" ? .distantFuture : .now() + 25) == .timedOut {
            if process.isRunning { process.terminate() }
            return (12, Data())
        }
        guard process.terminationReason == .exit else { return (-1, Data()) }
        // Only six short rate headers and the HTTP status can be emitted.
        return (process.terminationStatus, pipe.fileHandleForReading.readDataToEndOfFile())
    }

    static func authorize() -> Bool {
        run("authorize").0 == 0 && run("check").0 == 0
    }

    func fetch(completion: @escaping (ProviderState) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let (status, data) = Self.run("usage")
            completion(Self.decode(status: status, data: data))
        }
    }

    static func decode(status: Int32, data: Data) -> ProviderState {
        switch status {
        case 10: return .notConnected("Not connected.")
        case 11: return .notConnected(blockedMessage)
        case 12: return .failed("Claude request timed out.")
        case 13: return .failed("Could not reach api.anthropic.com.")
        case 0: break
        default: return .failed("JuiceClaude failed to run. Reinstall Juice.")
        }
        guard let headers = try? JSONDecoder().decode([String: String].self, from: data),
              let code = Int(headers["status"] ?? ""), (100...599).contains(code) else {
            return .failed("Invalid response from JuiceClaude.")
        }
        if code == 401 || code == 403 {
            return .notConnected("Token rejected (HTTP \(code)). Re-run `claude setup-token` and reconnect.")
        }
        guard (200...299).contains(code) || code == 429 else {
            return .failed("HTTP \(code) from api.anthropic.com.")
        }
        let windows = Parsing.anthropicWindows(headers: headers)
        guard !windows.isEmpty else {
            return .failed("No Claude usage headers (HTTP \(code)). Try again shortly.")
        }
        return .ok(planLabel: nil, windows: windows, rateLimited: code == 429)
    }

    static func friendlyNetworkMessage(_ error: Error) -> String {
        let ns = error as NSError
        switch ns.code {
        case NSURLErrorNotConnectedToInternet: return "You're offline."
        case NSURLErrorTimedOut: return "Request timed out."
        default: return ns.localizedDescription
        }
    }
}

// MARK: - OpenAI / ChatGPT

/// Reads the ChatGPT weekly window from chatgpt.com/backend-api/wham/usage using the
/// credentials the ChatGPT / Codex app already keeps at ~/.codex/auth.json.
///
/// The file is re-read on every poll on purpose: the ChatGPT app refreshes that access
/// token in the background, and re-reading is how we pick the new one up without a restart.
final class OpenAIProvider: UsageProvider {
    let name = "ChatGPT"
    private let session: URLSession
    private let authPath: URL

    init(session: URLSession = .shared, authPath: URL? = nil) {
        self.session = session
        if let authPath {
            self.authPath = authPath
        } else {
            let home = ProcessInfo.processInfo.environment["CODEX_HOME"]
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex").path
            self.authPath = URL(fileURLWithPath: home).appendingPathComponent("auth.json")
        }
    }

    func fetch(completion: @escaping (ProviderState) -> Void) {
        guard let data = try? Data(contentsOf: authPath),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any],
              let accessToken = tokens["access_token"] as? String, !accessToken.isEmpty else {
            completion(.notConnected("No ChatGPT credentials at \(authPath.path). Sign in to the ChatGPT or Codex app."))
            return
        }
        let accountID = tokens["account_id"] as? String

        var request = URLRequest(url: URL(string: "https://chatgpt.com/backend-api/wham/usage")!)
        request.timeoutInterval = 20
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Juice/1.0", forHTTPHeaderField: "User-Agent")
        if let accountID { request.setValue(accountID, forHTTPHeaderField: "chatgpt-account-id") }

        session.dataTask(with: request) { data, response, error in
            if let error {
                completion(.failed(AnthropicProvider.friendlyNetworkMessage(error)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failed("No response from chatgpt.com."))
                return
            }
            guard http.statusCode == 200, let data else {
                if http.statusCode == 401 || http.statusCode == 403 {
                    completion(.notConnected("ChatGPT session expired. Open the ChatGPT or Codex app to refresh it."))
                } else {
                    completion(.failed("HTTP \(http.statusCode) from chatgpt.com."))
                }
                return
            }
            guard let json = try? JSONSerialization.jsonObject(with: data),
                  let usage = Parsing.openAIUsage(json: json) else {
                completion(.failed("ChatGPT returned a shape Juice didn't recognise."))
                return
            }
            completion(.ok(planLabel: usage.planLabel, windows: usage.windows, rateLimited: usage.rateLimited))
        }.resume()
    }
}
