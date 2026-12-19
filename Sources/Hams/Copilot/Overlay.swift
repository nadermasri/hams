import AppKit
import SwiftUI

/// A floating, non-activating panel that stays above other windows (and full-screen apps)
/// and is excluded from screen sharing.
final class FloatingPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(contentRect: contentRect,
                   styleMask: [.nonactivatingPanel, .titled, .resizable, .fullSizeContentView],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        standardWindowButton(.closeButton)?.isHidden = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }
    // Allow typing in the question field without stealing focus from the call app until clicked.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class OverlayController {
    private var panel: FloatingPanel?
    private(set) var isVisible = false

    func show() {
        if panel == nil { build() }
        applySettings()
        panel?.orderFrontRegardless()
        isVisible = true
    }

    func hide() {
        panel?.orderOut(nil)
        isVisible = false
    }

    func toggle() { isVisible ? hide() : show() }

    func applySettings() {
        let s = AppSettings.shared
        panel?.alphaValue = s.overlayOpacity
        panel?.sharingType = s.hideFromScreenShare ? .none : .readOnly
    }

    private func build() {
        let size = NSSize(width: 380, height: 300)
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        // Top-centre, close to the camera, so glancing at it looks natural.
        let origin = NSPoint(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 8)
        let p = FloatingPanel(contentRect: NSRect(origin: origin, size: size))
        p.contentView = NSHostingView(rootView: CopilotView(controller: HamsController.shared))
        p.minSize = NSSize(width: 280, height: 160)
        panel = p
    }
}

struct CopilotView: View {
    @Bindable var controller: HamsController
    @State private var typed = ""
    @FocusState private var fieldFocused: Bool
    /// nil = the live/current answer; otherwise an index into earlier answers.
    @State private var historyIndex: Int?

    private var shownQuestion: String {
        if let i = historyIndex, controller.exchanges.indices.contains(i) { return controller.exchanges[i].question }
        return controller.currentQuestion
    }
    private var shownAnswer: String {
        if let i = historyIndex, controller.exchanges.indices.contains(i) { return controller.exchanges[i].answer }
        return controller.currentAnswer
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            Divider().opacity(0.4)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if !shownQuestion.isEmpty {
                        Text(shownQuestion)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(3)
                    }
                    if historyIndex == nil, let err = controller.answerError {
                        Label(err, systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.orange)
                    } else if shownAnswer.isEmpty {
                        Text(controller.isAnswering ? "Thinking…" : placeholder)
                            .font(.callout).foregroundStyle(.secondary)
                    } else {
                        MarkdownView(markdown: shownAnswer)
                            .font(.system(size: 14))
                    }
                    if let err = controller.errorMessage {
                        Text(err).font(.caption).foregroundStyle(.red)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if !controller.volatileThem.isEmpty {
                Text("“\(controller.volatileThem)”")
                    .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
            HStack(spacing: 6) {
                TextField("Ask anything…", text: $typed)
                    .textFieldStyle(.plain)
                    .focused($fieldFocused)
                    .onSubmit { controller.ask(typed); typed = "" }
                Button { controller.answerNow() } label: { Image(systemName: "sparkles") }
                    .buttonStyle(.borderless)
                    .help("Answer what was just said (⌥⇧Space)")
            }
            .padding(6)
            .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
        .onChange(of: controller.currentQuestion) { historyIndex = nil }   // new question → back to live
    }

    private func step(_ delta: Int) {
        let count = controller.exchanges.count
        guard count > 0 else { return }
        let current = historyIndex ?? count     // "live" sits after the last saved answer
        let next = current + delta
        historyIndex = next >= count ? nil : max(0, next)
    }

    private var placeholder: String {
        controller.isRunning ? "Listening… answers appear here when a question is asked."
                             : (controller.isStarting ? "Starting…" : "Not listening. Type a question below.")
    }

    private var header: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(controller.isRunning ? Color.green : Color.gray)
                .frame(width: 7, height: 7)
            Text("همس Hams").font(.caption.weight(.semibold))
            if controller.isAnswering { ProgressView().controlSize(.mini) }
            Spacer()
            if !controller.exchanges.isEmpty {
                Button { step(-1) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).disabled(historyIndex == 0)
                    .help("Earlier answer")
                Text(historyIndex.map { "\($0 + 1)/\(controller.exchanges.count)" } ?? "Live")
                    .font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Button { step(1) } label: { Image(systemName: "chevron.right") }
                    .buttonStyle(.borderless).disabled(historyIndex == nil)
                    .help("Later answer")
            }
            Text("⌥⇧H hide").font(.caption2).foregroundStyle(.tertiary)
            Button { controller.overlay.hide() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
    }
}
