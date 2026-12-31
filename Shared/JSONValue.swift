import Foundation

/// Minimal JSON tree for the parts of an OpenCode message that vary from tool
/// to tool (a shell command, an edit's diff metadata, a fetched page). Keeps
/// decoding tolerant and lets the phone format tool details without a model
/// per tool.
enum JSONValue: Codable, Sendable, Equatable {
  case string(String)
  case number(Double)
  case bool(Bool)
  case object([String: JSONValue])
  case array([JSONValue])
  case null

  init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    if container.decodeNil() {
      self = .null
    } else if let value = try? container.decode(Bool.self) {
      self = .bool(value)
    } else if let value = try? container.decode(Double.self) {
      self = .number(value)
    } else if let value = try? container.decode(String.self) {
      self = .string(value)
    } else if let value = try? container.decode([String: JSONValue].self) {
      self = .object(value)
    } else if let value = try? container.decode([JSONValue].self) {
      self = .array(value)
    } else {
      self = .null
    }
  }

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case let .string(value): try container.encode(value)
    case let .number(value): try container.encode(value)
    case let .bool(value): try container.encode(value)
    case let .object(value): try container.encode(value)
    case let .array(value): try container.encode(value)
    case .null: try container.encodeNil()
    }
  }

  subscript(key: String) -> JSONValue? {
    if case let .object(dictionary) = self { return dictionary[key] }
    return nil
  }

  var stringValue: String? {
    switch self {
    case let .string(value): value
    case let .number(value): value == value.rounded() ? String(Int(value)) : String(value)
    case let .bool(value): value ? "true" : "false"
    default: nil
    }
  }

  /// First string anywhere in the tree, for a tool with an unknown shape.
  var firstString: String? {
    switch self {
    case let .string(value): value
    case let .array(values): values.lazy.compactMap(\.firstString).first
    case let .object(values): values.keys.sorted().lazy.compactMap { values[$0]?.firstString }.first
    default: nil
    }
  }

  /// Text suitable for an expanded tool detail band.
  var prettyPrinted: String {
    switch self {
    case let .string(value): return value
    case let .number(value): return value == value.rounded() ? String(Int(value)) : String(value)
    case let .bool(value): return value ? "true" : "false"
    case .null: return "null"
    case .array, .object:
      guard let data = try? JSONEncoder().encode(self),
            let object = try? JSONSerialization.jsonObject(with: data),
            let pretty = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
            let string = String(data: pretty, encoding: .utf8)
      else { return "" }
      return string
    }
  }
}
