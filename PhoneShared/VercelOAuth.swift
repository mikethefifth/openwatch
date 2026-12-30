import CryptoKit
import Foundation
import Security

/// What the app keeps in the Keychain to read Token Pass usage: either a
/// pasted AI Gateway API key or the tokens from "Sign in with Vercel".
struct VercelCredential: Codable, Equatable, Sendable {
  enum Kind: String, Codable, Sendable {
    case apiKey
    case oauth
  }

  var kind: Kind
  var apiKey: String?
  var accessToken: String?
  var refreshToken: String?
  var expiresAt: Date?
  var teamID: String?
  var teamName: String?

  static func apiKey(_ key: String) -> VercelCredential {
    VercelCredential(kind: .apiKey, apiKey: key)
  }

  var isExpired: Bool {
    guard let expiresAt else { return false }
    return expiresAt < Date().addingTimeInterval(60)
  }

  /// Shown under the usage card.
  var accountLabel: String {
    switch kind {
    case .oauth:
      let team = teamName ?? teamID ?? "Vercel"
      return "Signed in with Vercel · \(team)"
    case .apiKey:
      return "AI Gateway API key"
    }
  }
}

enum VercelCredentialStore {
  private static let service = "com.freddymurrays.ocwatch.vercel"
  private static let account = "credential"
  /// The first builds stored only a pasted key under this account.
  private static let legacyAccount = "ai-gateway-key"

  static func load() -> VercelCredential? {
    if let data = read(account: account),
       let credential = try? JSONDecoder().decode(VercelCredential.self, from: data) {
      return credential
    }
    if let legacy = read(account: legacyAccount),
       let credential = try? JSONDecoder().decode(String.self, from: legacy),
       !credential.isEmpty {
      let migrated = VercelCredential.apiKey(credential)
      save(migrated)
      delete(account: legacyAccount)
      return migrated
    }
    return nil
  }

  static func save(_ credential: VercelCredential) {
    guard let data = try? JSONEncoder().encode(credential) else { return }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let attributes: [String: Any] = [kSecValueData as String: data]
    if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess { return }
    var insert = query
    insert[kSecValueData as String] = data
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    _ = SecItemAdd(insert as CFDictionary, nil)
  }

  static func clear() {
    delete(account: account)
    delete(account: legacyAccount)
  }

  private static func read(account: String) -> Data? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess else { return nil }
    return item as? Data
  }

  private static func delete(account: String) {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}

// MARK: - OAuth client

struct VercelTeam: Decodable, Hashable, Identifiable, Sendable {
  var id: String
  var slug: String?
  var name: String?

  var displayName: String {
    let value = name?.isEmpty == false ? name! : (slug ?? id)
    return value.isEmpty ? id : value
  }
}

struct VercelTokenResponse: Decodable, Sendable {
  var access_token: String
  var refresh_token: String?
  var expires_in: Double?
  var token_type: String?
  var scope: String?
}

enum VercelOAuthError: LocalizedError {
  case notConfigured
  case badStatus(Int, String?)
  case invalidResponse
  case stateMismatch
  case timedOut
  case reauthRequired
  case callback(String)
  case message(String)

  var errorDescription: String? {
    switch self {
    case .notConfigured: "Vercel sign-in isn’t configured in this build"
    case .badStatus(let code, let detail): detail ?? "Vercel answered \(code)"
    case .invalidResponse: "Vercel sent an unexpected response"
    case .stateMismatch: "The sign-in response didn’t match this request"
    case .timedOut: "Sign-in timed out. Try again."
    case .reauthRequired: "Your Vercel session expired. Sign in again."
    case .callback(let reason): reason
    case .message(let text): text
    }
  }
}

/// Sign in with Vercel (OAuth 2.0 / OIDC, authorization code + PKCE).
///
/// The OAuth App "OpenWatch" is registered as a public client
/// (`token_endpoint_auth_method=none`): there is no client secret, only the
/// public client ID and PKCE. It signs in members of the owning team and
/// allows one callback, `http://127.0.0.1:49555/callback` (Vercel accepts
/// http only on loopback).
///
/// A Vercel OAuth access token is accepted by `GET /v1/credits` when the
/// request carries `teamId` — the same endpoint the AI Gateway API key uses.
enum VercelOAuth {
  static let clientID = "cl_QGbyx56m5ZffiJ3SVWZSbLPDvrl7Jh4p"
  static let redirectURI = "http://127.0.0.1:49555/callback"
  static let loopbackPort: UInt16 = 49555
  static let scopes = "openid email profile offline_access"

  static let authorizeURL = URL(string: "https://vercel.com/oauth/authorize")!
  static let tokenURL = URL(string: "https://api.vercel.com/login/oauth/token")!
  static let teamsURL = URL(string: "https://api.vercel.com/v2/teams?limit=20")!

  struct Authorization: Sendable {
    var url: URL
    var state: String
    var codeVerifier: String
  }

  static func makeAuthorization() -> Authorization {
    let (verifier, challenge) = pkce()
    let state = randomURLSafeToken()
    let nonce = randomURLSafeToken()
    var components = URLComponents(url: authorizeURL, resolvingAgainstBaseURL: false)!
    components.queryItems = [
      URLQueryItem(name: "client_id", value: clientID),
      URLQueryItem(name: "redirect_uri", value: redirectURI),
      URLQueryItem(name: "response_type", value: "code"),
      URLQueryItem(name: "state", value: state),
      URLQueryItem(name: "nonce", value: nonce),
      URLQueryItem(name: "code_challenge", value: challenge),
      URLQueryItem(name: "code_challenge_method", value: "S256"),
      URLQueryItem(name: "scope", value: scopes),
    ]
    return Authorization(url: components.url!, state: state, codeVerifier: verifier)
  }

  static func exchange(code: String, codeVerifier: String) async throws -> VercelTokenResponse {
    try await tokenRequest([
      "grant_type": "authorization_code",
      "client_id": clientID,
      "code": code,
      "code_verifier": codeVerifier,
      "redirect_uri": redirectURI,
    ])
  }

  /// Rotates the refresh token; Vercel returns a new pair each time.
  static func refresh(_ credential: VercelCredential) async throws -> VercelCredential {
    guard let refreshToken = credential.refreshToken, !refreshToken.isEmpty else {
      throw VercelOAuthError.reauthRequired
    }
    let response: VercelTokenResponse
    do {
      response = try await tokenRequest([
        "grant_type": "refresh_token",
        "client_id": clientID,
        "refresh_token": refreshToken,
      ])
    } catch VercelOAuthError.badStatus(let code, _) where code == 400 || code == 401 {
      throw VercelOAuthError.reauthRequired
    }
    var updated = credential
    updated.accessToken = response.access_token
    if let rotated = response.refresh_token, !rotated.isEmpty {
      updated.refreshToken = rotated
    }
    updated.expiresAt = Date().addingTimeInterval(response.expires_in ?? 3600)
    return updated
  }

  static func teams(accessToken: String) async throws -> [VercelTeam] {
    var request = URLRequest(url: teamsURL)
    request.httpMethod = "GET"
    request.timeoutInterval = 20
    request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw VercelOAuthError.invalidResponse }
    guard http.statusCode == 200 else {
      throw VercelOAuthError.badStatus(http.statusCode, errorMessage(in: data))
    }
    struct Envelope: Decodable { var teams: [VercelTeam] }
    guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
      throw VercelOAuthError.invalidResponse
    }
    return envelope.teams
  }

  // MARK: Building blocks

  private static func tokenRequest(_ parameters: [String: String]) async throws -> VercelTokenResponse {
    var components = URLComponents()
    components.queryItems = parameters.map { URLQueryItem(name: $0.key, value: $0.value) }
    var request = URLRequest(url: tokenURL)
    request.httpMethod = "POST"
    request.timeoutInterval = 20
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = components.percentEncodedQuery?.data(using: .utf8)
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw VercelOAuthError.invalidResponse }
    guard http.statusCode == 200 else {
      throw VercelOAuthError.badStatus(http.statusCode, errorMessage(in: data))
    }
    guard let tokens = try? JSONDecoder().decode(VercelTokenResponse.self, from: data) else {
      throw VercelOAuthError.invalidResponse
    }
    return tokens
  }

  private static func errorMessage(in data: Data) -> String? {
    guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
    if let description = object["error_description"] as? String, !description.isEmpty { return description }
    if let error = object["error"] as? String, !error.isEmpty { return error }
    if let nested = object["error"] as? [String: Any], let message = nested["message"] as? String { return message }
    return nil
  }

  static func pkce() -> (verifier: String, challenge: String) {
    let verifier = randomURLSafeToken()
    let digest = SHA256.hash(data: Data(verifier.utf8))
    let challenge = base64URL(Data(digest))
    return (verifier, challenge)
  }

  static func randomURLSafeToken(byteCount: Int = 32) -> String {
    var bytes = [UInt8](repeating: 0, count: byteCount)
    if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
      for index in bytes.indices { bytes[index] = UInt8.random(in: 0...255) }
    }
    return base64URL(Data(bytes))
  }

  private static func base64URL(_ data: Data) -> String {
    data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}
