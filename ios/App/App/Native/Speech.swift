import AVFAudio
import CasyCore
import CasyUI
import Speech

/// Talking instead of typing (#100, #200), natively: Danish or English as Casy
/// is set. On iOS 26, Apple's on-phone dictation (`SpeechAnalyzer` with
/// `DictationTranscriber`, which the spike found takes Danish, #196); before
/// that `SFSpeechRecognizer`, as the web's plugin used, on the phone where it
/// can and Apple's servers where it can't (the privacy policy says so). Casy
/// only ever gets the text. `onHeard` has everything said so far.
@MainActor @Observable
final class SpeechInput {
    private(set) var listening = false
    /// Why it stopped or never started, in words for the person.
    private(set) var failure: String?

    @ObservationIgnored var onHeard: ((String) -> Void)?

    @ObservationIgnored private let audio = AVAudioEngine()
    @ObservationIgnored private var transcript = Transcript()
    @ObservationIgnored private var stopping: (() async -> Void)?

    private var locale: Locale { Locale(identifier: CasyStrings.language == "en" ? "en_GB" : "da_DK") }

    func toggle() async {
        if listening { await stop() } else { await start() }
    }

    func start() async {
        guard !listening else { return }
        failure = nil
        transcript = Transcript()
        #if DEBUG
            // Tests don't speak, but for the one that checks the microphone (#290).
            if TestLaunch.isActive && !TestLaunch.realMic { return }
        #endif
        guard await AVAudioApplication.requestRecordPermission(), await Self.speechAllowed() else {
            failure = CasyStrings.micDenied
            return
        }
        do {
            // Off the main thread: switching the audio session on can take a moment.
            try await Task.detached(priority: .userInitiated) {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .measurement, options: .duckOthers)
                try session.setActive(true, options: .notifyOthersOnDeactivation)
            }.value
            // iOS 26's dictation where it has the language and its model loads;
            // the older recognizer otherwise, from a clean microphone.
            if #available(iOS 26, *) {
                do {
                    stopping = try await startDictation()
                } catch {
                    releaseMicrophone()
                }
            }
            if stopping == nil { stopping = try startRecognizer() }
            listening = true
        } catch {
            failure = CasyStrings.micFailed
            await stop()
        }
    }

    func stop() async {
        // Never on: nothing to stop. Touching the microphone's input wakes the
        // audio hardware and held the screen still for half a second (as the
        // AI was asked, between the writing bar landing and the spinner).
        guard listening || stopping != nil || audio.isRunning else { return }
        releaseMicrophone()
        let finish = stopping
        stopping = nil
        listening = false
        await finish?()
        await Task.detached {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }.value
    }

    /// The microphone's tap off and the engine stopped, whatever got that far.
    private func releaseMicrophone() {
        audio.inputNode.removeTap(onBus: 0)
        if audio.isRunning { audio.stop() }
    }

    // iOS calls back from its own threads: with the answer about speech, and with
    // each piece of sound. A closure written in this main-thread class counts as
    // the main thread's, and Swift 6 stops the app when it runs anywhere else
    // (#290), so each such closure is made in a `nonisolated` function.

    nonisolated private static func speechAllowed() async -> Bool {
        await withCheckedContinuation { done in
            SFSpeechRecognizer.requestAuthorization { done.resume(returning: $0 == .authorized) }
        }
    }

    /// The microphone's own format. With no sound to be had (in a call, say) it is
    /// empty, and listening to it would stop the app: an error in words instead.
    private func microphoneFormat() throws -> AVAudioFormat {
        let format = audio.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else { throw CancellationError() }
        return format
    }

    private func heard(_ text: String, earlier: String = "") {
        transcript = hearSpeech(transcript, tidySpeech(text), earlier: tidySpeech(earlier))
        onHeard?(transcript.text)
    }

    // MARK: iOS 26: dictation on the phone

    /// Nil when the language has no dictation model: the older recognizer then.
    @available(iOS 26, *)
    private func startDictation() async throws -> (() async -> Void)? {
        guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: locale) else { return nil }
        let transcriber = DictationTranscriber(locale: locale, preset: .progressiveShortDictation)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            return nil
        }
        let microphone = try microphoneFormat()
        guard let converter = AVAudioConverter(from: microphone, to: format) else {
            return nil
        }
        let results = Task { [weak self] in
            // Finished sentences, and the one still being heard.
            var settled = ""
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                    if result.isFinal {
                        settled += text
                        self?.heard(settled)
                    } else {
                        self?.heard(settled + text)
                    }
                }
            } catch {
                self?.failure = CasyStrings.micFailed
            }
        }
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream()
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputSequence: stream)
        Self.send(audio.inputNode, in: microphone, through: converter, as: format, to: input)
        audio.prepare()
        try audio.start()
        return {
            input.finish()
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
            _ = await results.value
        }
    }

    /// Each piece of sound to the dictation, on the audio thread.
    @available(iOS 26, *)
    nonisolated private static func send(
        _ node: AVAudioInputNode, in microphone: AVAudioFormat, through converter: AVAudioConverter,
        as format: AVAudioFormat, to input: AsyncStream<AnalyzerInput>.Continuation
    ) {
        node.installTap(onBus: 0, bufferSize: 4096, format: microphone) { buffer, _ in
            if let converted = convert(buffer, with: converter, to: format) {
                input.yield(AnalyzerInput(buffer: converted))
            }
        }
    }

    /// The microphone's buffer in the model's format (another sample rate, as a rule).
    nonisolated private static func convert(
        _ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter, to format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var handedOver = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, state in
            if handedOver {
                state.pointee = .noDataNow
                return nil
            }
            handedOver = true
            state.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }

    // MARK: Before iOS 26: SFSpeechRecognizer

    private func startRecognizer() throws -> () async -> Void {
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw CancellationError()
        }
        let microphone = try microphoneFormat()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let failed = error != nil && result == nil
            Task { @MainActor in
                guard let self else { return }
                if let text { self.heard(text) }
                if failed && self.listening {
                    self.failure = CasyStrings.micFailed
                    await self.stop()
                }
            }
        }
        Self.send(audio.inputNode, in: microphone, to: request)
        audio.prepare()
        try audio.start()
        return {
            request.endAudio()
            task.finish()
        }
    }

    /// Each piece of sound to the older recognizer, on the audio thread.
    nonisolated private static func send(
        _ node: AVAudioInputNode, in microphone: AVAudioFormat, to request: SFSpeechAudioBufferRecognitionRequest
    ) {
        node.installTap(onBus: 0, bufferSize: 4096, format: microphone) { buffer, _ in
            request.append(buffer)
        }
    }
}
