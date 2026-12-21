import AVFoundation
import Speech

enum TranscriberError: LocalizedError {
    case unsupportedLocale(String), unavailable
    var errorDescription: String? {
        switch self {
        case .unsupportedLocale(let id): "On-device transcription doesn't support \(id) on this Mac."
        case .unavailable: "On-device transcription isn't available on this Mac."
        }
    }
}

/// On-device live transcription for one audio source, using Apple's SpeechAnalyzer (macOS 26+).
final class LiveTranscriber: @unchecked Sendable {
    /// Called with (text, isFinal). Volatile (non-final) results are replaced by later ones.
    /// Runs on the main thread, in order, and `stop()` returns only after the last one was handled.
    var onResult: (@MainActor @Sendable (String, Bool) -> Void)?

    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?
    private var targetFormat: AVAudioFormat?
    private var converter: AVAudioConverter?
    private let lock = NSLock()

    func start(localeID: String) async throws {
        guard SpeechTranscriber.isAvailable else { throw TranscriberError.unavailable }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: localeID)) else {
            throw TranscriberError.unsupportedLocale(localeID)
        }
        let transcriber = SpeechTranscriber(locale: locale,
                                            transcriptionOptions: [],
                                            reportingOptions: [.volatileResults],
                                            attributeOptions: [])
        // Downloads the language model the first time (a few hundred MB, once per language).
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.continuation = continuation
        self.analyzer = analyzer

        resultsTask = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    let isFinal = result.isFinal
                    await MainActor.run { self?.onResult?(text, isFinal) }
                }
            } catch {
                NSLog("Hams: transcription results ended: \(error.localizedDescription)")
            }
        }
        try await analyzer.start(inputSequence: stream)
    }

    /// Feed audio in any format; it is converted to what the analyzer wants. Safe to call from audio threads.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard let continuation, let targetFormat else { return }
        if buffer.format == targetFormat {
            continuation.yield(AnalyzerInput(buffer: buffer))
            return
        }
        if converter == nil || converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: targetFormat)
            converter?.primeMethod = .none
        }
        guard let converter else { return }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var error: NSError?
        let status = converter.convert(to: out, error: &error) { _, inputStatus in
            if consumed { inputStatus.pointee = .noDataNow; return nil }
            consumed = true
            inputStatus.pointee = .haveData
            return buffer
        }
        if status != .error, out.frameLength > 0 {
            continuation.yield(AnalyzerInput(buffer: out))
        }
    }

    func stop() async {
        let continuation = lock.withLock {
            let c = self.continuation
            self.continuation = nil
            return c
        }
        continuation?.finish()
        let analyzer = self.analyzer
        let resultsTask = self.resultsTask
        // Never let shutting down hang the app: give the analyzer a few seconds, then move on.
        await withTimeout(seconds: 4) {
            try? await analyzer?.finalizeAndFinishThroughEndOfInput()
            await resultsTask?.value
        }
        resultsTask?.cancel(); self.resultsTask = nil
        self.analyzer = nil
    }
}

/// Runs `operation`, but returns after `seconds` even if it hasn't finished.
func withTimeout(seconds: Double, _ operation: @escaping @Sendable () async -> Void) async {
    final class Once: @unchecked Sendable {
        private let lock = NSLock()
        private var done = false
        func claim() -> Bool { lock.withLock { if done { return false }; done = true; return true } }
    }
    let once = Once()
    await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
        Task { await operation(); if once.claim() { cont.resume() } }
        Task { try? await Task.sleep(for: .seconds(seconds)); if once.claim() { cont.resume() } }
    }
}
