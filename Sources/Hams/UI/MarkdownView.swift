import SwiftUI

/// Renders the block-level Markdown the AI writes: headings, bullets, numbered lists,
/// checkboxes, quotes, code blocks and paragraphs, with inline bold/italic/code/links.
struct MarkdownView: View {
    let markdown: String

    private enum Block: Hashable {
        case heading(Int, String)
        case bullet(Int, String)
        case numbered(Int, String, String)
        case task(Int, Bool, String)
        case quote(String)
        case code(String)
        case paragraph(String)
        case rule
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                view(for: block)
            }
        }
        .textSelection(.enabled)
    }

    @ViewBuilder private func view(for block: Block) -> some View {
        switch block {
        case .heading(let level, let text):
            HStack(spacing: 8) {
                if level <= 2 {
                    RoundedRectangle(cornerRadius: 2).fill(Theme.gradient).frame(width: 4, height: level == 1 ? 22 : 18)
                }
                inline(text)
                    .font(level == 1 ? .title2.bold() : level == 2 ? .title3.bold() : .headline)
            }
            .padding(.top, level <= 2 ? 12 : 4)
        case .bullet(let indent, let text):
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(indent > 0 ? "◦" : "•").foregroundStyle(indent > 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.accent))
                    .fontWeight(.bold)
                inline(text)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .numbered(let indent, let n, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(n).").foregroundStyle(.secondary).monospacedDigit()
                inline(text)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .task(let indent, let done, let text):
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: done ? "checkmark.circle.fill" : "circle").foregroundStyle(done ? AnyShapeStyle(.green) : AnyShapeStyle(Theme.accent))
                inline(text).strikethrough(done)
            }
            .padding(.leading, CGFloat(indent) * 18)
        case .quote(let text):
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1).fill(Theme.gradient).frame(width: 3)
                inline(text).padding(.vertical, 8)
                Spacer(minLength: 0)
            }
            .padding(.trailing, 10)
            .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        case .code(let text):
            Text(text)
                .font(.system(.callout, design: .monospaced))
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
        case .paragraph(let text):
            inline(text)
        case .rule:
            Divider().padding(.vertical, 4)
        }
    }

    private func inline(_ s: String) -> Text {
        let attributed = (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        return Text(attributed)
    }

    private var blocks: [Block] {
        var result: [Block] = []
        var paragraph: [String] = []
        var code: [String]? = nil

        func flush() {
            if !paragraph.isEmpty { result.append(.paragraph(paragraph.joined(separator: " "))); paragraph = [] }
        }

        for raw in markdown.components(separatedBy: "\n") {
            if raw.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if let c = code { result.append(.code(c.joined(separator: "\n"))); code = nil }
                else { flush(); code = [] }
                continue
            }
            if code != nil { code?.append(raw); continue }

            let indent = (raw.prefix(while: { $0 == " " || $0 == "\t" }).reduce(0) { $0 + ($1 == "\t" ? 4 : 1) }) / 2
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { flush(); continue }

            if line.hasPrefix("#") {
                let level = line.prefix(while: { $0 == "#" }).count
                if level <= 6, line.dropFirst(level).hasPrefix(" ") {
                    flush(); result.append(.heading(level, String(line.dropFirst(level + 1)))); continue
                }
            }
            if line == "---" || line == "***" { flush(); result.append(.rule); continue }
            if line.hasPrefix("- [ ] ") || line.hasPrefix("* [ ] ") {
                flush(); result.append(.task(indent, false, String(line.dropFirst(6)))); continue
            }
            if line.lowercased().hasPrefix("- [x] ") || line.lowercased().hasPrefix("* [x] ") {
                flush(); result.append(.task(indent, true, String(line.dropFirst(6)))); continue
            }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                flush(); result.append(.bullet(indent, String(line.dropFirst(2)))); continue
            }
            if let dot = line.firstIndex(of: "."), line[..<dot].allSatisfy(\.isNumber), !line[..<dot].isEmpty,
               line[line.index(after: dot)...].hasPrefix(" ") {
                flush()
                result.append(.numbered(indent, String(line[..<dot]), String(line[line.index(dot, offsetBy: 2)...])))
                continue
            }
            if line.hasPrefix("> ") { flush(); result.append(.quote(String(line.dropFirst(2)))); continue }
            paragraph.append(line)
        }
        if let c = code { result.append(.code(c.joined(separator: "\n"))) }
        flush()
        return result
    }
}
