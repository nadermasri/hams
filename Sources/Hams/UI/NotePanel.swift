import SwiftUI

extension View {
    /// A white page on the grey desk: rounded, hairline border, soft shadow.
    func card(radius: CGFloat = 16) -> some View {
        self
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .background(
                RoundedRectangle(cornerRadius: radius)
                    .fill(Theme.page)
                    .shadow(color: .black.opacity(0.05), radius: 6, y: 2)
            )
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(Theme.hairline, lineWidth: 1))
    }
}

/// A rounded tab button: filled with a soft accent when selected.
struct PillTab: View {
    let title: String
    var icon: String? = nil
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 12.5, weight: selected ? .semibold : .medium)).lineLimit(1).fixedSize()
            }
            .padding(.horizontal, 11).padding(.vertical, 6)
            .background(
                Capsule().fill(selected ? AnyShapeStyle(Color.primary.opacity(0.08))
                                        : AnyShapeStyle(Color.primary.opacity(hover ? 0.06 : 0)))
            )
            .foregroundStyle(selected ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

/// The AI Assistant tab: a chat about this note, with suggested questions.
struct AssistantChat: View {
    @Bindable var session: Session
    private var controller: HamsController { .shared }
    @State private var text = ""
    @FocusState private var focused: Bool

    private let suggestions = [
        "Summarize this in 3 bullets",
        "Explain the hardest part simply",
        "Quiz me with 3 questions",
        "What should I review before the exam?",
    ]

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        message(fromUser: false, text: "Hi! Ask me anything about this note. I'll answer from your notes and the transcript.")
                        if session.chat.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(suggestions, id: \.self) { q in
                                    Button { send(q) } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: "arrow.up.right").font(.caption2)
                                            Text(q).font(.caption)
                                        }
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .overlay(Capsule().strokeBorder(Theme.hairline, lineWidth: 1))
                                        .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.leading, 38)
                        }
                        ForEach(session.chat) { m in
                            message(fromUser: m.fromUser, text: m.text).id(m.id)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: session.chat.last?.text) { proxy.scrollTo(session.chat.last?.id, anchor: .bottom) }
            }
            Rectangle().fill(Theme.hairline).frame(height: 1)
            HStack(spacing: 8) {
                TextField("Ask about this note…", text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit { send(text) }
                if controller.chatting.contains(session.id) {
                    ProgressView().controlSize(.small)
                } else {
                    Button { send(text) } label: {
                        Image(systemName: "arrow.up")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Theme.onInk)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(text.isEmpty ? AnyShapeStyle(Color.secondary.opacity(0.4)) : AnyShapeStyle(Theme.ink)))
                    }
                    .buttonStyle(.plain)
                    .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .padding(10)
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12))
            .padding(10)
            if !session.chat.isEmpty {
                Button("Clear chat") { session.chat = [] }
                    .buttonStyle(.link).font(.caption2).padding(.bottom, 8)
            }
        }
    }

    private func send(_ q: String) {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !controller.chatting.contains(session.id) else { return }
        controller.chat(about: session, q)
        text = ""
    }

    @ViewBuilder private func message(fromUser: Bool, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Group {
                if fromUser {
                    Text("You").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Circle().fill(Color.secondary.opacity(0.5)))
                } else {
                    Image(systemName: "sparkles").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.onInk)
                        .frame(width: 28, height: 28).background(Circle().fill(Theme.ink))
                }
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(fromUser ? "You" : "Assistant").font(.caption.weight(.semibold))
                if text.isEmpty {
                    ProgressView().controlSize(.small)
                } else if fromUser {
                    Text(text).font(.callout).textSelection(.enabled)
                } else {
                    MarkdownView(markdown: text).font(.callout)
                }
            }
            Spacer(minLength: 0)
        }
    }
}
