import SwiftUI

struct MenuBarView: View {
    @Bindable var controller: HamsController
    @Bindable var settings = AppSettings.shared
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                HamsLogo(size: 26)
                Text("Hams").font(.system(size: 17, weight: .bold, design: .rounded))
                Text("همس").font(.callout.weight(.semibold)).foregroundStyle(Theme.gradient)
                Spacer()
                if !controller.enhancing.isEmpty {
                    ProgressView().controlSize(.small)
                    Text("Writing notes…").font(.caption).foregroundStyle(.secondary)
                }
            }

            if !SetupStatus.shared.essentialsReady && !controller.isRecording {
                Button { showMain(); controller.selectedSessionID = nil } label: {
                    Label("Finish setting up Hams (\(SetupStatus.shared.readyCount) of 4)", systemImage: "sparkles")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
            }

            if controller.isRunning || controller.isStarting {
                runningSection
            } else {
                startSection
            }

            if let err = controller.errorMessage {
                Text(err).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            Divider()
            HStack {
                Button("Open Hams") { showMain() }
                Button("New note") { controller.newNote(); showMain() }
                Spacer()
                Button { NSApp.activate(); openSettings() } label: { Image(systemName: "gearshape") }
                Button { NSApp.terminate(nil) } label: { Image(systemName: "power") }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 320)
        .hamsTint()
        .onAppear { controller.openWindowAction = openWindow }
    }

    private var startSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Start a session").font(.caption).foregroundStyle(.secondary)
            HStack {
                big("Call notes", "phone.bubble.fill", Theme.accent) { controller.start(mode: .notes, kind: .call) }
                big("Class notes", "graduationcap.fill", Theme.accent) { controller.start(mode: .notes, kind: .classroom) }
                big("Copilot", "sparkles", Theme.accent) { controller.start(mode: .copilot, kind: .interview) }
            }
            Button { NSApp.activate(); openWindow(id: "practice") } label: {
                Label("Practice an interview", systemImage: "person.wave.2")
            }
            .buttonStyle(.borderless)
            Picker("Language", selection: $settings.language) {
                ForEach(AppSettings.languages, id: \.id) { Text($0.label).tag($0.id) }
            }
            Toggle("Call audio (Zoom, Meet, Teams…)", isOn: $settings.captureSystemAudio)
            Toggle("Microphone", isOn: $settings.captureMic)
        }
        .toggleStyle(.checkbox)
    }

    private var runningSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(.red).frame(width: 8, height: 8)
                Text(controller.isStarting ? "Starting…" : "\(controller.mode.label) · \(controller.kind.label)")
                    .font(.headline)
                Spacer()
                LevelMeter(level: max(controller.micLevel, controller.systemLevel))
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    Text(Session.timestamp(controller.elapsed)).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LiveTranscriptView(controller: controller, compact: true)
                        .id("bottom")
                }
                .frame(height: 150)
                .onChange(of: controller.segments.count) { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            HStack {
                if controller.mode == .copilot {
                    Button("Show/hide overlay") { controller.overlay.toggle() }
                }
                Spacer()
                Button(role: .destructive) { controller.stop() } label: { Label("Stop", systemImage: "stop.fill") }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func big(_ title: String, _ icon: String, _ color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title2).foregroundStyle(color)
                Text(title).font(.caption.weight(.medium))
            }
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }

    private func showMain() {
        NSApp.activate()
        openWindow(id: "main")
    }
}

struct LiveTranscriptView: View {
    let controller: HamsController
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if controller.segments.isEmpty && controller.volatileMe.isEmpty && controller.volatileThem.isEmpty {
                Text("Listening… speech will appear here.").foregroundStyle(.secondary).font(.caption)
            }
            ForEach(controller.segments.suffix(compact ? 30 : 10_000)) { seg in
                SegmentRow(segment: seg)
            }
            if !controller.volatileThem.isEmpty {
                SegmentRow(segment: Segment(speaker: .them, text: controller.volatileThem, time: controller.elapsed)).opacity(0.5)
            }
            if !controller.volatileMe.isEmpty {
                SegmentRow(segment: Segment(speaker: .me, text: controller.volatileMe, time: controller.elapsed)).opacity(0.5)
            }
        }
        .font(.caption)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct SegmentRow: View {
    let segment: Segment
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(segment.speaker.rawValue)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(segment.speaker == .me ? Color.accentColor : Color.orange)
                .frame(width: 34, alignment: .leading)
            Text(segment.text).textSelection(.enabled)
        }
    }
}
