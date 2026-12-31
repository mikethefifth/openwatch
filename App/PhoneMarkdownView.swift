import SwiftUI
import UIKit

/// Lightweight Markdown renderer for the phone transcript. It follows the
/// OpenCode app's transcript language: readable prose, quiet headings and
/// lists, full-width code bands, tables, and task items.
struct PhoneMarkdownView: View {
  let text: String

  var body: some View {
    let blocks = PhoneMarkdownParser.parse(text)
    VStack(alignment: .leading, spacing: 14) {
      ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
        PhoneMarkdownBlockView(block: block)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

enum PhoneMarkdownBlock {
  case heading(level: Int, text: String)
  case paragraph(String)
  case code(language: String?, text: String)
  case quote(String)
  case list(ordered: Bool, items: [String])
  case tasks([PhoneTaskItem])
  case table(headers: [String], rows: [[String]])
  case rule
}

struct PhoneTaskItem {
  var state: PhoneTaskState
  var text: String
}

enum PhoneTaskState {
  case todo
  case partial
  case done
}

private struct PhoneMarkdownBlockView: View {
  let block: PhoneMarkdownBlock

  var body: some View {
    switch block {
    case let .heading(level, text):
      heading(level: level, text: text)
    case let .paragraph(text):
      Text(PhoneInlineMarkdown.attributed(text, size: 16, color: OCPhone.bodyText))
        .lineSpacing(4)
        .textSelection(.enabled)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    case let .code(language, text):
      PhoneCodeBlock(language: language, code: text)
    case let .quote(text):
      HStack(alignment: .top, spacing: 12) {
        RoundedRectangle(cornerRadius: 1.5)
          .fill(OCPhone.accent.opacity(0.75))
          .frame(width: 3)
        Text(PhoneInlineMarkdown.attributed(text, size: 15, color: OCPhone.weak))
          .italic()
          .lineSpacing(4)
          .textSelection(.enabled)
          .fixedSize(horizontal: false, vertical: true)
      }
      .fixedSize(horizontal: false, vertical: true)
    case let .list(ordered, items):
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(items.enumerated()), id: \.offset) { index, item in
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(ordered ? "\(index + 1)." : "•")
              .font(.footnote.monospacedDigit())
              .foregroundStyle(.secondary)
              .frame(width: ordered ? 26 : 14, alignment: ordered ? .trailing : .center)
            Text(PhoneInlineMarkdown.attributed(item, size: 16, color: OCPhone.bodyText))
              .lineSpacing(4)
              .textSelection(.enabled)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    case let .tasks(items):
      VStack(alignment: .leading, spacing: 8) {
        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
          HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: taskIcon(item.state))
              .font(.system(size: 15, weight: .semibold))
              .foregroundStyle(taskTint(item.state))
              .frame(width: 20)
            Text(PhoneInlineMarkdown.attributed(
              item.text,
              size: 16,
              color: item.state == .done ? OCPhone.weak : OCPhone.bodyText
            ))
            .strikethrough(item.state == .done, color: OCPhone.dim)
            .lineSpacing(4)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
    case let .table(headers, rows):
      PhoneMarkdownTable(headers: headers, rows: rows)
    case .rule:
      Rectangle()
        .fill(Color.primary.opacity(0.12))
        .frame(height: 1)
        .padding(.vertical, 4)
    }
  }

  private func heading(level: Int, text: String) -> some View {
    let size: CGFloat
    let weight: Font.Weight
    switch level {
    case 1:
      size = 24
      weight = .bold
    case 2:
      size = 21
      weight = .semibold
    case 3:
      size = 18
      weight = .bold
    case 4:
      size = 17
      weight = .semibold
    default:
      size = 16
      weight = .semibold
    }
    return Text(PhoneInlineMarkdown.attributed(text, size: size, weight: weight, color: OCPhone.text))
      .lineSpacing(3)
      .textSelection(.enabled)
      .fixedSize(horizontal: false, vertical: true)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, level <= 2 ? 6 : 2)
  }

  private func taskIcon(_ state: PhoneTaskState) -> String {
    switch state {
    case .todo: "square"
    case .partial: "dot.square"
    case .done: "checkmark.square.fill"
    }
  }

  private func taskTint(_ state: PhoneTaskState) -> Color {
    switch state {
    case .todo: OCPhone.dim
    case .partial: OCPhone.accent
    case .done: OCPhone.ok
    }
  }
}

/// Inline Markdown with OpenCode-like code and link styling.
@MainActor
enum PhoneInlineMarkdown {
  static func attributed(
    _ text: String,
    size: CGFloat,
    weight: Font.Weight = .regular,
    color: Color = OCPhone.bodyText
  ) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    var string = (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    string.font = OCPhone.body(size, weight: weight)
    string.foregroundColor = color

    var codeRanges: [Range<AttributedString.Index>] = []
    var linkRanges: [Range<AttributedString.Index>] = []
    for run in string.runs {
      if run.inlinePresentationIntent?.contains(.code) == true {
        codeRanges.append(run.range)
      }
      if run.link != nil {
        linkRanges.append(run.range)
      }
    }
    for range in codeRanges {
      string[range].font = .system(size: max(11, size - 1), weight: .regular, design: .monospaced)
      string[range].foregroundColor = OCPhone.text
      string[range].backgroundColor = Color.white.opacity(0.07)
    }
    for range in linkRanges {
      string[range].foregroundColor = OCPhone.accent
      string[range].underlineStyle = .single
    }
    return string
  }
}

private struct PhoneCodeBlock: View {
  let language: String?
  let code: String
  @State private var copied = false

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      HStack(spacing: 8) {
        Text((language ?? "code").uppercased())
          .font(.caption2.weight(.semibold))
          .tracking(0.8)
          .foregroundStyle(.secondary)
          .lineLimit(1)
        Spacer(minLength: 0)
        Button {
          UIPasteboard.general.string = code
          copied = true
          Task {
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
          }
        } label: {
          Image(systemName: copied ? "checkmark" : "doc.on.doc")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(copied ? OCPhone.ok : Color.secondary)
            .frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Copy code")
      }
      .padding(.leading, OWSpace.lg)
      .padding(.trailing, OWSpace.xs)
      .frame(minHeight: 44)

      Divider()

      ScrollView(.horizontal, showsIndicators: false) {
        Text(code)
          .font(.system(size: 13.5, weight: .regular, design: .monospaced))
          .foregroundStyle(OCPhone.text)
          .lineSpacing(4)
          .textSelection(.enabled)
          .padding(OWSpace.lg)
          .fixedSize(horizontal: true, vertical: true)
      }
    }
    .chatMaterial(in: RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous))
  }
}

private struct PhoneMarkdownTable: View {
  let headers: [String]
  let rows: [[String]]

  private var columns: Int {
    max(headers.count, rows.map(\.count).max() ?? 0)
  }

  var body: some View {
    ScrollView(.horizontal, showsIndicators: false) {
      Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 10) {
        GridRow {
          ForEach(0..<columns, id: \.self) { column in
            Text(PhoneInlineMarkdown.attributed(
              cell(headers, column),
              size: 14,
              weight: .semibold,
              color: OCPhone.text
            ))
            .fixedSize(horizontal: false, vertical: true)
          }
        }
        ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
          GridRow {
            ForEach(0..<columns, id: \.self) { column in
              Text(PhoneInlineMarkdown.attributed(
                cell(row, column),
                size: 14,
                color: OCPhone.bodyText
              ))
              .fixedSize(horizontal: false, vertical: true)
            }
          }
        }
      }
      .padding(OWSpace.lg)
      .textSelection(.enabled)
    }
    .chatMaterial(in: RoundedRectangle(cornerRadius: OWRadius.lg, style: .continuous))
  }

  private func cell(_ values: [String], _ column: Int) -> String {
    column < values.count ? values[column] : ""
  }
}

// MARK: - Parser

enum PhoneMarkdownParser {
  static func parse(_ raw: String) -> [PhoneMarkdownBlock] {
    let normalized = raw
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\r", with: "\n")
    let lines = normalized.components(separatedBy: "\n")
    var blocks: [PhoneMarkdownBlock] = []
    var index = 0

    while index < lines.count {
      let line = lines[index]
      let trimmed = line.trimmingCharacters(in: .whitespaces)

      if trimmed.isEmpty {
        index += 1
        continue
      }

      if trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~") {
        let fence = trimmed.hasPrefix("```") ? "```" : "~~~"
        let language = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
        var codeLines: [String] = []
        index += 1
        while index < lines.count {
          if lines[index].trimmingCharacters(in: .whitespaces).hasPrefix(fence) {
            index += 1
            break
          }
          codeLines.append(lines[index])
          index += 1
        }
        blocks.append(.code(language: language.isEmpty ? nil : language, text: codeLines.joined(separator: "\n")))
        continue
      }

      if let heading = heading(trimmed) {
        blocks.append(.heading(level: heading.level, text: heading.text))
        index += 1
        continue
      }

      if isRule(trimmed) {
        blocks.append(.rule)
        index += 1
        continue
      }

      if line.contains("|"), index + 1 < lines.count, isTableSeparator(lines[index + 1]) {
        let headers = tableCells(line)
        index += 2
        var rows: [[String]] = []
        while index < lines.count {
          let candidate = lines[index]
          if candidate.trimmingCharacters(in: .whitespaces).isEmpty || !candidate.contains("|") { break }
          rows.append(tableCells(candidate))
          index += 1
        }
        blocks.append(.table(headers: headers, rows: rows))
        continue
      }

      if trimmed.hasPrefix(">") {
        var quoteLines: [String] = []
        while index < lines.count {
          let candidate = lines[index].trimmingCharacters(in: .whitespaces)
          guard candidate.hasPrefix(">") else { break }
          var content = String(candidate.dropFirst())
          if content.hasPrefix(" ") { content.removeFirst() }
          quoteLines.append(content)
          index += 1
        }
        blocks.append(.quote(quoteLines.joined(separator: "\n")))
        continue
      }

      if unorderedItem(line) != nil {
        var taskItems: [PhoneTaskItem] = []
        var plainItems: [String] = []
        while index < lines.count, let candidate = unorderedItem(lines[index]) {
          if let task = taskItem(candidate) {
            if !plainItems.isEmpty {
              blocks.append(.list(ordered: false, items: plainItems))
              plainItems = []
            }
            taskItems.append(task)
          } else {
            if !taskItems.isEmpty {
              blocks.append(.tasks(taskItems))
              taskItems = []
            }
            plainItems.append(candidate)
          }
          index += 1
        }
        if !taskItems.isEmpty { blocks.append(.tasks(taskItems)) }
        if !plainItems.isEmpty { blocks.append(.list(ordered: false, items: plainItems)) }
        continue
      }

      if let first = orderedItem(line) {
        var items = [first]
        index += 1
        while index < lines.count, let next = orderedItem(lines[index]) {
          items.append(next)
          index += 1
        }
        blocks.append(.list(ordered: true, items: items))
        continue
      }

      var paragraphLines: [String] = []
      while index < lines.count {
        let candidate = lines[index]
        let candidateTrimmed = candidate.trimmingCharacters(in: .whitespaces)
        if candidateTrimmed.isEmpty { break }
        if !paragraphLines.isEmpty && isBlockStart(candidate) { break }
        paragraphLines.append(candidateTrimmed)
        index += 1
      }
      if !paragraphLines.isEmpty {
        blocks.append(.paragraph(paragraphLines.joined(separator: " ")))
      } else {
        index += 1
      }
    }
    return blocks
  }

  private static func heading(_ line: String) -> (level: Int, text: String)? {
    let hashes = line.prefix { $0 == "#" }
    guard (1...6).contains(hashes.count) else { return nil }
    let rest = line.dropFirst(hashes.count)
    guard rest.isEmpty || rest.hasPrefix(" ") else { return nil }
    return (hashes.count, rest.trimmingCharacters(in: .whitespaces))
  }

  private static func isRule(_ line: String) -> Bool {
    let stripped = line.replacingOccurrences(of: " ", with: "")
    guard stripped.count >= 3, let first = stripped.first, "-*_".contains(first) else { return false }
    return stripped.allSatisfy { $0 == first }
  }

  private static func unorderedItem(_ line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard trimmed.count >= 2, let first = trimmed.first, "-*+".contains(first) else { return nil }
    let rest = trimmed.dropFirst()
    guard rest.first == " " || rest.first == "\t" else { return nil }
    return rest.trimmingCharacters(in: .whitespaces)
  }

  private static func orderedItem(_ line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    let digits = trimmed.prefix { $0.isNumber }
    guard !digits.isEmpty else { return nil }
    let rest = trimmed.dropFirst(digits.count)
    guard let punctuation = rest.first, punctuation == "." || punctuation == ")" else { return nil }
    let after = rest.dropFirst()
    guard after.first == " " || after.first == "\t" else { return nil }
    return after.trimmingCharacters(in: .whitespaces)
  }

  private static func taskItem(_ item: String) -> PhoneTaskItem? {
    let lower = item.lowercased()
    if lower.hasPrefix("[ ]") {
      return PhoneTaskItem(state: .todo, text: item.dropFirst(3).trimmingCharacters(in: .whitespaces))
    }
    if lower.hasPrefix("[x]") {
      return PhoneTaskItem(state: .done, text: item.dropFirst(3).trimmingCharacters(in: .whitespaces))
    }
    if lower.hasPrefix("[~]") {
      return PhoneTaskItem(state: .partial, text: item.dropFirst(3).trimmingCharacters(in: .whitespaces))
    }
    return nil
  }

  private static func tableCells(_ line: String) -> [String] {
    var text = line.trimmingCharacters(in: .whitespaces)
    if text.hasPrefix("|") { text.removeFirst() }
    if text.hasSuffix("|") { text.removeLast() }
    return text.split(separator: "|", omittingEmptySubsequences: false)
      .map { $0.trimmingCharacters(in: .whitespaces) }
  }

  private static func isTableSeparator(_ line: String) -> Bool {
    let cells = tableCells(line)
    guard !cells.isEmpty else { return false }
    return cells.allSatisfy { cell in
      !cell.isEmpty && cell.contains("-") && cell.allSatisfy { $0 == "-" || $0 == ":" || $0 == " " }
    }
  }

  private static func isBlockStart(_ line: String) -> Bool {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.hasPrefix("```") || trimmed.hasPrefix("~~~")
      || heading(trimmed) != nil
      || isRule(trimmed)
      || trimmed.hasPrefix(">")
      || unorderedItem(line) != nil
      || orderedItem(line) != nil
  }
}
