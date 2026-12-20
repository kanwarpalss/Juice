import Foundation

// Standalone by design. Only a fixed request and allowlisted rate headers cross
// this boundary. No credential, response body, URL argument or redirect.
final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

let args = Array(CommandLine.arguments.dropFirst())
guard args == ["authorize"] || args == ["usage"] || args == ["check"] else { exit(64) }
let token: String
switch Keychain.read(account: Keychain.anthropicAccount, interactive: args == ["authorize"]) {
case .missing: exit(10)
case .blocked: exit(11)
case .token(let value): token = value
}
if args != ["usage"] { exit(0) }

var request = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
request.httpMethod = "POST"
request.timeoutInterval = 20
request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
request.setValue("claude-code/2.1.126", forHTTPHeaderField: "User-Agent")
request.setValue("application/json", forHTTPHeaderField: "Content-Type")
request.httpBody = Data(#"{"model":"claude-haiku-4-5-20251001","max_tokens":1,"messages":[{"role":"user","content":"x"}]}"#.utf8)
let config = URLSessionConfiguration.ephemeral
config.timeoutIntervalForResource = 22
config.urlCredentialStorage = nil
config.httpCookieStorage = nil
let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
session.dataTask(with: request) { _, response, error in
    if let error = error as? URLError {
        exit(error.code == .timedOut ? 12 : 13)
    }
    guard error == nil, let http = response as? HTTPURLResponse else { exit(13) }
    var output = ["status": String(http.statusCode)]
    for period in ["5h", "7d", "7d-opus"] {
        for field in ["utilization", "reset"] {
            let key = "anthropic-ratelimit-unified-\(period)-\(field)"
            if let value = http.value(forHTTPHeaderField: key), value.utf8.count <= 80,
               value.range(of: #"^[0-9.:TZ+ -]+$"#, options: .regularExpression) != nil {
                output[key] = value
            }
        }
    }
    do { FileHandle.standardOutput.write(try JSONEncoder().encode(output)) }
    catch { exit(14) }
    exit(0)
}.resume()
dispatchMain()
