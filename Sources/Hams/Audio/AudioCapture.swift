import AVFoundation
import ScreenCaptureKit
import CoreMedia

typealias BufferHandler = @Sendable (AVAudioPCMBuffer) -> Void

enum CaptureError: LocalizedError {
    case micDenied, noMic, noDisplay, formatFailed
    var errorDescription: String? {
        switch self {
        case .micDenied: "Microphone access was denied. Turn it on in System Settings › Privacy & Security › Microphone."
        case .noMic: "No microphone found. Connect one, or pick it in System Settings › Sound › Input, then try again."
        case .noDisplay: "No display found for system audio capture."
        case .formatFailed: "Could not read the audio format."
        }
    }
}

/// Captures the microphone ("Me").
final class MicCapture {
    /// Called on the main thread if the microphone is lost and can't be restarted.
    var onLost: (@MainActor () -> Void)?

    private let engine = AVAudioEngine()
    private var handler: BufferHandler?
    private var observer: NSObjectProtocol?

    func start(_ handler: @escaping BufferHandler) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw CaptureError.micDenied }
        self.handler = handler
        try startEngine()
        // The engine stops by itself when the input changes (AirPods connected, mic unplugged…).
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            Task { @MainActor in await self?.restart() }
        }
    }

    @MainActor private func restart() async {
        for _ in 0..<5 {
            guard handler != nil else { return }   // stopped meanwhile
            if engine.isRunning { return }
            if (try? startEngine()) != nil { return }
            try? await Task.sleep(for: .seconds(1))   // the new device may need a moment
        }
        if handler != nil { onLost?() }
    }

    private func startEngine() throws {
        guard let handler else { return }
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // Installing a tap with an empty format (no microphone) would crash.
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CaptureError.noMic }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { buffer, _ in handler(buffer) }
        engine.prepare()
        try engine.start()
    }

    func stop() {
        handler = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

/// Captures everything the Mac plays (Zoom, Meet, Teams…) — the other side of the call ("Them").
/// Uses ScreenCaptureKit; macOS asks for Screen & System Audio Recording permission the first time.
final class SystemAudioCapture: NSObject, SCStreamOutput, SCStreamDelegate {
    /// Called on the main thread if macOS ends the capture.
    var onLost: (@MainActor () -> Void)?

    private var stream: SCStream?
    private var handler: BufferHandler?
    private let queue = DispatchQueue(label: "hams.systemaudio")

    func start(_ handler: @escaping BufferHandler) async throws {
        self.handler = handler
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw CaptureError.noDisplay }
        let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])

        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = 48_000
        config.channelCount = 1
        // We only want audio; keep the video side as cheap as possible.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)

        let stream = SCStream(filter: filter, configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid, let buffer = sampleBuffer.pcmBuffer() else { return }
        handler?(buffer)
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        NSLog("Hams: system audio stream stopped: \(error.localizedDescription)")
        Task { @MainActor [onLost] in onLost?() }
    }
}

extension CMSampleBuffer {
    /// Copies the audio in this sample buffer into an AVAudioPCMBuffer.
    func pcmBuffer() -> AVAudioPCMBuffer? {
        guard let desc = formatDescription,
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(desc) else { return nil }
        var streamDesc = asbd.pointee
        guard let format = AVAudioFormat(streamDescription: &streamDesc) else { return nil }
        let frames = AVAudioFrameCount(numSamples)
        guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return nil }
        buffer.frameLength = frames
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            self, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
        return status == noErr ? buffer : nil
    }
}
