import Foundation
import Network

/// One-shot HTTP listener on 127.0.0.1 used as the OAuth redirect target.
/// Vercel only accepts https callbacks (http is allowed on loopback), so the
/// browser is sent back to this local socket with `?code=…&state=…`.
final class OAuthLoopbackListener: @unchecked Sendable {
  private let queue = DispatchQueue(label: "com.freddymurrays.ocwatch.oauth")
  private var listener: NWListener?
  private let lock = NSLock()
  private var continuation: CheckedContinuation<String, Error>?
  private var expectedState: String?
  private var finished = false

  init(port: UInt16) throws {
    guard let nwPort = NWEndpoint.Port(rawValue: port) else {
      throw VercelOAuthError.message("Invalid sign-in port")
    }
    let parameters = NWParameters.tcp
    parameters.allowLocalEndpointReuse = true
    parameters.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: nwPort)
    let listener: NWListener
    do {
      listener = try NWListener(using: parameters)
    } catch {
      throw VercelOAuthError.message("Couldn’t open the local sign-in port (\(port)). Is another sign-in still waiting?")
    }
    listener.newConnectionHandler = { [weak self] connection in
      self?.handle(connection)
    }
    listener.start(queue: queue)
    self.listener = listener
  }

  deinit {
    listener?.cancel()
  }

  /// Resolves with the authorization code once the browser lands on
  /// `/callback`. `state` must match the value sent to the authorize endpoint.
  func waitForCode(expectedState: String, timeout: TimeInterval = 300) async throws -> String {
    try await withCheckedThrowingContinuation { continuation in
      lock.lock()
      self.continuation = continuation
      self.expectedState = expectedState
      lock.unlock()
      queue.asyncAfter(deadline: .now() + timeout) { [weak self] in
        self?.finish(.failure(VercelOAuthError.timedOut))
      }
    }
  }

  func cancel() {
    finish(.failure(VercelOAuthError.message("Sign-in was cancelled")))
  }

  private func handle(_ connection: NWConnection) {
    connection.start(queue: queue)
    connection.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, _, _ in
      guard let self else {
        connection.cancel()
        return
      }
      guard let data, let request = String(data: data, encoding: .utf8),
            let firstLine = request.components(separatedBy: "\r\n").first else {
        connection.cancel()
        return
      }
      // "GET /callback?code=…&state=… HTTP/1.1"
      let parts = firstLine.components(separatedBy: " ")
      guard parts.count >= 2,
            let components = URLComponents(string: "http://127.0.0.1" + parts[1]),
            components.path == "/callback" else {
        respond(connection, status: "404 Not Found", body: Self.page(title: "Not found", message: "This is the OpenWatch sign-in endpoint."))
        return
      }
      var items: [String: String] = [:]
      for item in components.queryItems ?? [] { items[item.name] = item.value ?? "" }

      if let error = items["error"] {
        let description = items["error_description"] ?? error
        respond(connection, status: "200 OK", body: Self.page(title: "Sign-in wasn’t completed", message: description))
        finish(.failure(VercelOAuthError.callback(description)))
        return
      }
      guard let code = items["code"], !code.isEmpty else {
        respond(connection, status: "400 Bad Request", body: Self.page(title: "Sign-in failed", message: "No authorization code was returned."))
        finish(.failure(VercelOAuthError.invalidResponse))
        return
      }
      lock.lock()
      let expected = expectedState
      lock.unlock()
      if let expected, items["state"] != expected {
        respond(connection, status: "400 Bad Request", body: Self.page(title: "Sign-in failed", message: "The response didn’t match this request."))
        finish(.failure(VercelOAuthError.stateMismatch))
        return
      }
      respond(connection, status: "200 OK", body: Self.page(title: "You’re signed in", message: "You can close this tab and return to OpenWatch."))
      finish(.success(code))
    }
  }

  private func respond(_ connection: NWConnection, status: String, body: String) {
    let payload = Data(body.utf8)
    let header = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(payload.count)\r\nConnection: close\r\nCache-Control: no-store\r\n\r\n"
    connection.send(content: Data(header.utf8) + payload, completion: .contentProcessed { _ in connection.cancel() })
  }

  private func finish(_ result: Result<String, Error>) {
    lock.lock()
    guard !finished, let continuation else {
      lock.unlock()
      return
    }
    finished = true
    self.continuation = nil
    lock.unlock()
    listener?.cancel()
    continuation.resume(with: result)
  }

  private static func page(title: String, message: String) -> String {
    """
    <!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><title>\(title)</title></head>
    <body style="margin:0;background:#121212;color:#f2f2f2;font-family:-apple-system,system-ui,sans-serif;display:grid;place-items:center;min-height:100vh">
    <main style="text-align:center;padding:24px"><div style="font-family:ui-monospace,monospace;color:#fab283;font-weight:800;letter-spacing:2px">OPENWATCH</div>
    <h1 style="font-size:24px;margin:12px 0 8px">\(title)</h1><p style="color:#9e9e9e;margin:0">\(message)</p></main></body></html>
    """
  }
}
