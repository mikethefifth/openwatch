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

  static func fetch(apiKey: String) async throws -> VercelUsage {
    var request = URLRequest(url: creditsURL)
    request.httpMethod = "GET"
    request.timeoutInterval = 15
    request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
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

/// The AI Gateway API key lives in the Keychain, never in the shared app-group
/// defaults the widgets read.
enum VercelKeyStore {
  private static let service = "com.freddymurrays.ocwatch.vercel"
  private static let account = "ai-gateway-key"

  static func load() -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let data = item as? Data,
          let token = String(data: data, encoding: .utf8),
          !token.isEmpty else { return nil }
    return token
  }

  @discardableResult
  static func save(_ key: String) -> Bool {
    let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return false }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let attributes: [String: Any] = [kSecValueData as String: Data(trimmed.utf8)]
    if SecItemUpdate(query as CFDictionary, attributes as CFDictionary) == errSecSuccess { return true }
    var insert = query
    insert[kSecValueData as String] = Data(trimmed.utf8)
    insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
    return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
  }

  static func clear() {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    SecItemDelete(query as CFDictionary)
  }
}
