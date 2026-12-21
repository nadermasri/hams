import SwiftUI

/// A strip under the note header while recording: animated waveform, sources, and the latest words.
struct RecordingBanner: View {
    @Bindable private var controller = HamsController.shared

    var body: some View {
        HStack(spacing: 14) {
            LiveWaveform(level: max(controller.micLevel, controller.systemLevel))
                .frame(width: 64, height: 26)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 8) {
                    Text(controller.isStopping ? "Finishing…" : controller.isStarting ? "Getting ready…" : "Listening")
                        .font(.system(size: 13, weight: .semibold))
                    if controller.hearingMic { source("mic.fill", "Mic", level: controller.micLevel) }
                    if controller.hearingCall { source("speaker.wave.2.fill", "Call audio", level: controller.systemLevel) }
                }
                Text(controller.seemsSilent ? "Hams isn't hearing anything. Check the microphone in System Settings › Sound › Input."
                     : controller.latestLine.isEmpty ? "Say something, or wait for the class to start. Words appear here as Hams hears them."
                                                   : controller.latestLine)
                    .font(.caption)
                    .foregroundStyle(controller.seemsSilent ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .lineLimit(controller.seemsSilent ? 2 : 1)
                    .truncationMode(.head)
                    .animation(.easeOut(duration: 0.2), value: controller.latestLine)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Theme.wash, in: RoundedRectangle(cornerRadius: 12))
    }

    private func source(_ icon: String, _ name: String, level: Double) -> some View {
        Label(name, systemImage: icon)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background((level > 0.08 ? Theme.accent : Color.secondary).opacity(0.18), in: Capsule())
            .foregroundStyle(level > 0.08 ? Theme.accent : .secondary)
            .animation(.easeOut(duration: 0.2), value: level > 0.08)
    }
}

/// Bars that breathe with the input level.
struct LiveWaveform: View {
    let level: Double

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(alignment: .center, spacing: 3) {
                ForEach(0..<9, id: \.self) { i in
                    let wave = (sin(t * 6 + Double(i) * 0.8) + 1) / 2
                    let shape = 1 - abs(Double(i) - 4) / 5
                    let h = 4 + (level * 0.85 + 0.15) * shape * (0.45 + 0.55 * wave) * 22
                    Capsule()
                        .fill(Theme.gradient)
                        .frame(width: 4, height: h)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
