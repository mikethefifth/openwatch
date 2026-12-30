import Foundation
import Security

/// Vercel AI Gateway / Token Pass usage, shaped from
/// `GET https://ai-gateway.vercel.sh/v1/credits`.
///
/// The response mixes strings and numbers, and Token Pass adds `granted`
/// only on some tiers, so parsing is lenient and the monthly grant falls back
/// to five times the 5-hour window limit (the window is 20% of the allowance
/// on the $5 Token Pass tier).
struct VercelUsage: Codable, Equatable, Sendable {
  struct PassWindow: Codable, Equatable, Sendable {
    var limitUSD: Double
    var usedUSD: Double
    var startedAt: Date?
    var resetsAt: Date?

    var fractionUsed: Double {
      guard limitUSD > 0 else { return 0 }
      return min(1, max(0, usedUSD / limitUSD))
    }

    var remainingUSD: Double { max(0, limitUSD - usedUSD) }
  }

  var balanceUSD: Double?
  var totalUsedUSD: Double?
  var passRemainingUSD: Double?
  var passGrantedUSD: Double?
  var passResetsAt: Date?
  var window: PassWindow?
  var fetchedAt: Date = .distantPast

  var monthlyGrantUSD: Double? {
    if let passGrantedUSD, passGrantedUSD > 0 { return passGrantedUSD }
    if let window, window.limitUSD > 0 { return window.limitUSD / 0.2 }
    return nil
  }

  var passUsedUSD: Double? {
    guard let grant = monthlyGrantUSD, let remaining = passRemainingUSD else { return nil }
    return min(grant, max(0, grant - remaining))
  }

  var passFraction: Double? {
    guard let used = passUsedUSD, let grant = monthlyGrantUSD, grant > 0 else { return nil }
    return min(1, used / grant)
  }

  var hasPass: Bool { passRemainingUSD != nil || window != nil }
  var hasData: Bool { hasPass || balanceUSD != nil }

  static let demo = VercelUsage(
    balanceUSD: 95.50,
    totalUsedUSD: 4.50,
    passRemainingUSD: 12.34,
    passGrantedUSD: nil,
    passResetsAt: Date().addingTimeInterval(11 * 24 * 3600),
    window: PassWindow(
      limitUSD: 4.00,
      usedUSD: 1.25,
      startedAt: Date().addingTimeInterval(-2 * 3600),
      resetsAt: Date().addingTimeInterval(3 * 3600)
    ),
    fetchedAt: Date()
  )
}

enum VercelUsageError: LocalizedError {
  case badStatus(Int)
  case malformed

  var errorDescription: String? {
    switch self {
    case .badStatus(401), .badStatus(403): "Vercel rejected that key"
    case .badStatus(let code): "Vercel answered \(code)"
    case .malformed: "Couldn’t read the usage response"
    }
  }
}

enum VercelUsageClient {
  static let creditsURL = URL(string: "https://ai-gateway.vercel.sh/v1/credits")!

  /// An AI Gateway key infers its team; a Vercel OAuth access token has to
  /// name the team in the query string.
  static func fetch(credential: VercelCredential) async throws -> VercelUsage {
    switch credential.kind {
    case .apiKey:
      guard let key = credential.apiKey, !key.isEmpty else { throw VercelUsageError.malformed }
      return try await fetch(token: key, teamID: nil)
    case .oauth:
      guard let token = credential.accessToken, !token.isEmpty,
            let teamID = credential.teamID, !teamID.isEmpty else { throw VercelUsageError.malformed }
      return try await fetch(token: token, teamID: teamID)
    }
  }

  static func fetch(token: String, teamID: String?) async throws -> VercelUsage {
    var components = URLComponents(url: creditsURL, resolvingAgainstBaseURL: false)!
    if let teamID, !teamID.isEmpty {
      components.queryItems = [URLQueryItem(name: "teamId", value: teamID)]
    }
    var request = URLRequest(url: components.url ?? creditsURL)
    request.httpMethod = "GET"
    request.timeoutInterval = 15
    request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let http = response as? HTTPURLResponse else { throw VercelUsageError.malformed }
    guard http.statusCode == 200 else { throw VercelUsageError.badStatus(http.statusCode) }
    return try parse(data)
  }

  static func parse(_ data: Data, now: Date = Date()) throws -> VercelUsage {
    guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
      throw VercelUsageError.malformed
    }
    guard root["balance"] != nil || root["token_pass"] is [String: Any] else {
      throw VercelUsageError.malformed
    }
    let pass = root["token_pass"] as? [String: Any]
    var window: VercelUsage.PassWindow?
    if let raw = pass?["window"] as? [String: Any],
       let limit = number(raw["limit"]),
       let used = number(raw["used"]) {
      window = VercelUsage.PassWindow(
        limitUSD: limit,
        usedUSD: used,
        startedAt: date(raw["started_at"]),
        resetsAt: date(raw["resets_at"])
      )
    }
    return VercelUsage(
      balanceUSD: number(root["balance"]),
      totalUsedUSD: number(root["total_used"]),
      passRemainingUSD: number(pass?["remaining"]),
      passGrantedUSD: number(pass?["granted"]),
      passResetsAt: date(pass?["resets_at"]),
      window: window,
      fetchedAt: now
    )
  }

  private static func number(_ value: Any?) -> Double? {
    if let number = value as? NSNumber { return number.doubleValue }
    if let text = value as? String { return Double(text) }
    return nil
  }

  private static func date(_ value: Any?) -> Date? {
    guard let text = value as? String, !text.isEmpty else { return nil }
    let fractional = ISO8601DateFormatter()
    fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let parsed = fractional.date(from: text) { return parsed }
    let plain = ISO8601DateFormatter()
    plain.formatOptions = [.withInternetDateTime]
    return plain.date(from: text)
  }
}

enum VercelUsageStore {
  private static let key = "phone.vercel.usage.v1"
  private static var defaults: UserDefaults? { UserDefaults(suiteName: PhoneGlanceStore.appGroup) }

  static func save(_ usage: VercelUsage) {
    guard let data = try? JSONEncoder().encode(usage) else { return }
    defaults?.set(data, forKey: key)
  }

  static func load() -> VercelUsage? {
    guard let data = defaults?.data(forKey: key) else { return nil }
    return try? JSONDecoder().decode(VercelUsage.self, from: data)
  }

  static func clear() {
    defaults?.removeObject(forKey: key)
  }
}
