import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Quiz mode

/// One card at a time: think of the answer, reveal, then mark "Got it" or "Missed".
/// At the end you see your score and can retry only the cards you missed.
struct QuizView: View {
    let title: String
    let allCards: [Flashcard]
    @Environment(\.dismiss) private var dismiss
    @State private var cards: [Flashcard] = []
    @State private var index = 0
    @State private var revealed = false
    @State private var correct = 0
    @State private var missed: [Flashcard] = []

    var body: some View {
        VStack(spacing: 20) {
            HStack {
                Text(title).font(.headline).lineLimit(1)
                Spacer()
                if index < cards.count { Text("\(index + 1) / \(cards.count)").monospacedDigit().foregroundStyle(.secondary) }
                Button("Done") { dismiss() }
            }
            ProgressView(value: Double(min(index, cards.count)), total: Double(max(cards.count, 1)))

            if index < cards.count {
                let card = cards[index]
                VStack(spacing: 16) {
                    Text(card.question)
                        .font(.title2.weight(.semibold))
                        .multilineTextAlignment(.center)
                    if revealed {
                        Divider()
                        Text(card.answer).font(.title3).multilineTextAlignment(.center).foregroundStyle(.secondary)
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: 220)
                .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 16))
                .textSelection(.enabled)

                if revealed {
                    HStack(spacing: 12) {
                        Button { mark(false) } label: { Label("Missed", systemImage: "xmark").frame(minWidth: 110) }
                            .keyboardShortcut("1", modifiers: [])
                            .tint(.orange)
                        Button { mark(true) } label: { Label("Got it", systemImage: "checkmark").frame(minWidth: 110) }
                            .keyboardShortcut("2", modifiers: [])
                            .tint(.green)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    Text("Keys: 1 missed · 2 got it").font(.caption).foregroundStyle(.tertiary)
                } else {
                    Button { revealed = true } label: { Text("Show answer").frame(minWidth: 160) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .keyboardShortcut(.space, modifiers: [])
                    Text("Space shows the answer").font(.caption).foregroundStyle(.tertiary)
                }
            } else {
                results
            }
            Spacer(minLength: 0)
        }
        .padding(24)
        .frame(width: 560, height: 480)
        .onAppear { restart(with: allCards) }
    }

    private var results: some View {
        VStack(spacing: 14) {
            let pct = cards.isEmpty ? 0 : Int(Double(correct) / Double(cards.count) * 100)
            Image(systemName: pct >= 80 ? "star.circle.fill" : "graduationcap.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(pct >= 80 ? .yellow : .accentColor)
            Text("\(correct) of \(cards.count) correct (\(pct)%)").font(.title2.bold())
            HStack {
                if !missed.isEmpty {
                    Button("Retry \(missed.count) missed") { restart(with: missed) }.buttonStyle(.borderedProminent)
                }
                Button("Start over") { restart(with: allCards) }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 220)
    }

    private func mark(_ gotIt: Bool) {
        if gotIt { correct += 1 } else { missed.append(cards[index]) }
        index += 1
        revealed = false
    }

    private func restart(with set: [Flashcard]) {
        cards = set.shuffled()
        index = 0; correct = 0; missed = []; revealed = false
    }
}

// MARK: - Export

enum Exporter {
    /// Anki-importable text: one card per line, question <tab> answer.
    static func ankiText(_ cards: [Flashcard]) -> String {
        cards.map { card in
            let clean: (String) -> String = { $0.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: "<br>") }
            return "\(clean(card.question))\t\(clean(card.answer))"
        }.joined(separator: "\n")
    }

    @MainActor
    static func save(_ text: String, suggestedName: String, ext: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: ext) ?? .plainText]
        panel.nameFieldStringValue = suggestedName.replacingOccurrences(of: "/", with: "-") + "." + ext
        if panel.runModal() == .OK, let url = panel.url {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    /// Paginated PDF of the note, laid out on Letter/A4-size pages.
    @MainActor
    static func savePDF(_ session: Session) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let name = session.title.isEmpty ? "Note" : session.title
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-") + ".pdf"
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let info = NSPrintInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        info.topMargin = 54; info.bottomMargin = 54; info.leftMargin = 60; info.rightMargin = 60
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        let width = info.paperSize.width - info.leftMargin - info.rightMargin

        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: width, height: 100))
        text.textStorage?.setAttributedString(attributed(for: session))
        text.sizeToFit()
        let op = NSPrintOperation(view: text, printInfo: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = false
        op.run()
    }

    static func attributed(for session: Session) -> NSAttributedString {
        let out = NSMutableAttributedString()
        let body = NSFont.systemFont(ofSize: 11.5)
        func add(_ s: String, font: NSFont, color: NSColor = .black, indent: CGFloat = 0, spacingBefore: CGFloat = 0) {
            let p = NSMutableParagraphStyle()
            p.headIndent = indent; p.firstLineHeadIndent = indent > 0 ? indent - 10 : 0
            p.paragraphSpacingBefore = spacingBefore; p.paragraphSpacing = 3
            out.append(inline(s + "\n", font: font, color: color, paragraph: p))
        }
        add(session.title.isEmpty ? "Note" : session.title, font: .boldSystemFont(ofSize: 22))
        add("\(session.date.formatted(date: .long, time: .shortened)) · \(session.kind.label)\(session.folder.isEmpty ? "" : " · \(session.folder)")",
            font: .systemFont(ofSize: 10), color: .darkGray)
        if !session.summary.isEmpty { add(session.summary, font: .systemFont(ofSize: 11.5), color: .darkGray, spacingBefore: 8) }

        let notes = session.enhancedNotes.isEmpty ? session.userNotes : session.enhancedNotes
        for raw in notes.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            let level = (raw.prefix(while: { $0 == " " }).count) / 2
            if line.isEmpty { continue }
            if line.hasPrefix("### ") { add(String(line.dropFirst(4)), font: .boldSystemFont(ofSize: 12.5), spacingBefore: 6) }
            else if line.hasPrefix("## ") { add(String(line.dropFirst(3)), font: .boldSystemFont(ofSize: 15), spacingBefore: 10) }
            else if line.hasPrefix("# ") { add(String(line.dropFirst(2)), font: .boldSystemFont(ofSize: 18), spacingBefore: 12) }
            else if line.hasPrefix("- [ ] ") || line.hasPrefix("- [x] ") {
                add("☐ " + line.dropFirst(6), font: body, indent: CGFloat(level + 1) * 16)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                add("•  " + line.dropFirst(2), font: body, indent: CGFloat(level + 1) * 16)
            } else { add(line, font: body) }
        }

        if !session.flashcards.isEmpty {
            add("Flashcards", font: .boldSystemFont(ofSize: 15), spacingBefore: 14)
            for c in session.flashcards {
                add("Q: \(c.question)", font: .boldSystemFont(ofSize: 11.5), spacingBefore: 4)
                add("A: \(c.answer)", font: body, color: .darkGray)
            }
        }
        return out
    }

    /// Applies **bold** spans; strips other inline markers.
    private static func inline(_ s: String, font: NSFont, color: NSColor, paragraph: NSParagraphStyle) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        for (i, part) in s.replacingOccurrences(of: "`", with: "").components(separatedBy: "**").enumerated() {
            result.append(NSAttributedString(string: part, attributes: [
                .font: i.isMultiple(of: 2) ? font : bold, .foregroundColor: color, .paragraphStyle: paragraph
            ]))
        }
        return result
    }
}
