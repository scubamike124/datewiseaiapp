// Adapted from AI LIVE: scubamike124/amber-chat-ios, branch claude/kolvana-voice-bargein @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// App/Avatar/AmberDuplexListener.swift. The capture, voice-processing I/O (echo cancellation), on-device recognition,
// segment rotation and utterance-end logic are unchanged. Differences for DateWise:
//  - no level meter / level model (DateWise has its own avatar levels), so the RMS is computed inline;
//  - no AmberDictation dependency: failures are a small local enum, permissions are the ones DateWise already asked
//    for through speech_to_text (checked, not re-requested);
//  - the locale comes from Dart (es-MX / es-US / es-ES / en-US, resolved there); on-device recognition is required
//    only where the device supports it for that locale (DateWise already allowed Apple to choose the mode);
//  - deployment target is iOS 15: Task.sleep(nanoseconds:) and an availability check for the ducking configuration;
//  - the simulator is not refused: voice processing simply stays off there.
// This is the single audio engine of the app's microphone: it replaces the earlier dictation loop.

import AVFoundation
import Foundation
import Speech

/// The audio-thread half of the duplex listener. One instance is shared between the realtime tap callback and
/// the main actor, and every field is guarded by one lock. Nothing is stored: audio goes to the speech
/// recognizer and is reduced to a level number; no buffer is kept.
final class AmberDuplexTapState: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var detector: AmberVoiceActivityDetector
    private var companionSpeaking = false
    private let onEvent: @Sendable (AmberVoiceActivityEvent) -> Void

    init(config: AmberVoiceActivityConfig, onEvent: @escaping @Sendable (AmberVoiceActivityEvent) -> Void) {
        detector = AmberVoiceActivityDetector(config: config)
        self.onEvent = onEvent
    }

    func setRequest(_ newRequest: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        request = newRequest
        lock.unlock()
    }

    func setCompanionSpeaking(_ speaking: Bool) {
        lock.lock()
        companionSpeaking = speaking
        lock.unlock()
    }

    /// Called on the realtime audio thread for every captured buffer.
    func process(_ buffer: AVAudioPCMBuffer) {
        let frames = Int(buffer.frameLength)
        let rate = buffer.format.sampleRate
        var decibels: Float = -120
        if let channels = buffer.floatChannelData, frames > 0 {
            var sum: Float = 0
            let samples = channels[0]
            for index in 0..<frames { sum += samples[index] * samples[index] }
            decibels = AmberVoiceActivityDetector.decibels(amplitude: (sum / Float(frames)).squareRoot())
        }
        lock.lock()
        let target = request
        var event: AmberVoiceActivityEvent?
        if frames > 0, rate > 0 {
            event = detector.process(
                decibels: decibels, duration: Double(frames) / rate, companionSpeaking: companionSpeaking
            )
        }
        lock.unlock()
        target?.append(buffer)
        if let event { onEvent(event) }
    }
}

/// Continuous listening for a hands-free conversation: the microphone stays open, there is no push-to-talk, and the
/// voice-processing I/O unit cancels the companion's own voice from the input so the person can interrupt it.
/// Speech is recognised one utterance at a time; an utterance ends after a pause. Nothing is recorded or stored.
///
/// Static review only (as in AI LIVE): echo cancellation quality, route changes and recognizer behaviour need a
/// device run.
@MainActor
final class AmberDuplexListener {
    enum Failure: Error, Equatable {
        case speechPermission
        case unsupported
        case interrupted
    }

    private(set) var isListening = false
    private(set) var isPreparing = false
    /// Live transcript of the utterance in progress; empty between utterances.
    private(set) var partialTranscript = ""
    /// True when the voice-processing unit (echo cancellation) is on. False means the barge-in rule is the
    /// stricter, un-cancelled one.
    private(set) var echoCancellationActive = false {
        didSet { if echoCancellationActive != oldValue { onEchoCancellationChange?(echoCancellationActive) } }
    }
    private(set) var failure: Failure?

    /// Voice started or ended, from the voice activity detector.
    var onVoiceEvent: ((AmberVoiceActivityEvent) -> Void)?
    /// An utterance ended; the text may be empty (noise, a cough, the companion's own echo).
    var onUtterance: ((String) -> Void)?
    /// The live transcript changed (only while the person, not the companion, is the one being heard).
    var onPartial: ((String) -> Void)?
    var onEchoCancellationChange: ((Bool) -> Void)?
    /// Capture stopped by itself (route lost, repeated recognizer failure).
    var onFailure: (() -> Void)?

    private let engine = AVAudioEngine()
    private var tapState: AmberDuplexTapState?
    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var activeID: UUID?
    private var segmentID = 0
    private var segmentStartedAt = ProcessInfo.processInfo.systemUptime
    private var latestText = ""
    private var finishing = false
    private var voiceActive = false
    private var companionSpeaking = false
    private var rapidFailures = 0
    private var fallbackTask: Task<Void, Never>?
    private var rotationTask: Task<Void, Never>?
    private var hasTap = false
    private var hasAudioSession = false
    /// The engine's input node was touched. Never touch it otherwise: on a device without input hardware, asking
    /// for it can abort.
    private var usedInput = false

    private static let longestSegment: TimeInterval = 50
    private static let rapidFailureLimit = 5

    /// What was heard so far in the utterance in progress (for tap-to-stop).
    var currentText: String { latestText.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Start and stop

    /// Starts capture for [localeIdentifier]. Speech permission is already asked for by DateWise (speech_to_text);
    /// it is only checked here.
    func start(localeIdentifier: String) async {
        guard activeID == nil else { return }
        let id = UUID()
        activeID = id
        isPreparing = true
        failure = nil

        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            teardown()
            failure = .speechPermission
            return
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
              recognizer.isAvailable else {
            teardown()
            failure = .unsupported
            return
        }

        do {
            try beginCapture(recognizer: recognizer, id: id)
        } catch {
            teardown()
            failure = .interrupted
        }
    }

    func stop() {
        guard activeID != nil else { return }
        teardown()
    }

    /// Tells the listener whether the companion is speaking, which selects the stricter barge-in rule and starts
    /// a fresh recognition segment so the companion's own words are not part of the next transcript.
    func setCompanionSpeaking(_ speaking: Bool) {
        tapState?.setCompanionSpeaking(speaking)
        guard speaking != companionSpeaking else { return }
        companionSpeaking = speaking
        if speaking, isListening, !finishing, !voiceActive { rotateSegment() }
    }

    // MARK: Capture

    private func beginCapture(recognizer: SFSpeechRecognizer, id: UUID) throws {
        let session = AVAudioSession.sharedInstance()
        // Voice chat mode turns on the system's echo cancellation and gain control for the microphone, and keeps
        // the speaker route so the person can talk while the companion answers.
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        guard session.isInputAvailable else { throw Failure.interrupted }
        try session.setActive(true)
        hasAudioSession = true

        usedInput = true
        let input = engine.inputNode
        var processed = false
        do {
            try input.setVoiceProcessingEnabled(true)
            processed = input.isVoiceProcessingEnabled
        } catch {
            processed = false
        }
        if processed, #available(iOS 17.0, *) {
            // Do not lower other audio while the person speaks; the companion's voice is that audio.
            input.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(
                enableAdvancedDucking: false, duckingLevel: .min
            )
        }
        echoCancellationActive = processed

        // The format must be read after voice processing is switched on: it changes the input format.
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0, format.sampleRate > 0 else { throw Failure.interrupted }

        self.recognizer = recognizer
        let state = AmberDuplexTapState(
            config: processed ? .echoCancelled : .unprocessed,
            onEvent: Self.voiceForwarder(owner: self)
        )
        state.setCompanionSpeaking(companionSpeaking)
        tapState = state
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(state))
        hasTap = true

        beginSegment()
        engine.prepare()
        try engine.start()
        isListening = true
        isPreparing = false
        startRotation(id: id)
    }

    private func beginSegment() {
        guard let recognizer, activeID != nil else { return }
        segmentID += 1
        let segment = segmentID
        finishing = false
        latestText = ""
        partialTranscript = ""
        segmentStartedAt = ProcessInfo.processInfo.systemUptime

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        self.request = request
        tapState?.setRequest(request)
        // The recognizer calls this on a background queue; it is built in a nonisolated helper so it does not
        // inherit main-actor isolation (which aborts at runtime off the main thread).
        let handler = Self.recognitionHandler { [weak self] text, isFinal, failed in
            Task { @MainActor [weak self] in
                self?.handleRecognition(segment: segment, text: text, isFinal: isFinal, failed: failed)
            }
        }
        recognitionTask = recognizer.recognitionTask(with: request, resultHandler: handler)
    }

    /// Drops the current recognition task and request without delivering anything.
    private func discardSegment() {
        fallbackTask?.cancel()
        fallbackTask = nil
        tapState?.setRequest(nil)
        request?.endAudio()
        recognitionTask?.cancel()
        request = nil
        recognitionTask = nil
    }

    private func rotateSegment() {
        discardSegment()
        beginSegment()
    }

    private func startRotation(id: UUID) {
        rotationTask?.cancel()
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard !Task.isCancelled, let self, self.activeID == id else { return }
                // On-device recognition tasks do not run forever; start a new one while the person is quiet.
                let age = ProcessInfo.processInfo.systemUptime - self.segmentStartedAt
                if age > Self.longestSegment, !self.finishing, !self.voiceActive { self.rotateSegment() }
            }
        }
    }

    // MARK: Events

    private func handleVoice(_ event: AmberVoiceActivityEvent) {
        guard activeID != nil, isListening else { return }
        switch event {
        case .voiceStarted:
            voiceActive = true
            onVoiceEvent?(event)
        case .voiceEnded:
            voiceActive = false
            onVoiceEvent?(event)
            endUtterance()
        }
    }

    /// Silence followed speech: stop feeding the recognizer and wait briefly for its final text.
    private func endUtterance() {
        guard !finishing else { return }
        finishing = true
        let segment = segmentID
        tapState?.setRequest(nil)
        request?.endAudio()
        fallbackTask?.cancel()
        fallbackTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 900_000_000)
            guard !Task.isCancelled, let self, self.segmentID == segment else { return }
            self.deliverSegment()
        }
    }

    private func handleRecognition(segment: Int, text: String?, isFinal: Bool, failed: Bool) {
        guard segment == segmentID, activeID != nil else { return }
        if let text, text != latestText {
            latestText = text
            partialTranscript = text
            // Only the person's words are shown: not what leaks in while the companion talks and nobody has
            // started speaking.
            if voiceActive || !companionSpeaking { onPartial?(text) }
        }
        guard isFinal || failed else { return }
        if failed, latestText.isEmpty {
            // A recognizer that keeps failing straight away would otherwise restart in a tight loop.
            if ProcessInfo.processInfo.systemUptime - segmentStartedAt < 1 { rapidFailures += 1 } else { rapidFailures = 0 }
            if rapidFailures >= Self.rapidFailureLimit {
                teardown()
                failure = .interrupted
                onFailure?()
                return
            }
        } else {
            rapidFailures = 0
        }
        deliverSegment()
    }

    private func deliverSegment() {
        guard activeID != nil else { return }
        let text = latestText.trimmingCharacters(in: .whitespacesAndNewlines)
        discardSegment()
        beginSegment()
        onUtterance?(text)
    }

    /// The audio route or session was lost (call, Siri, unplugged headphones, background): stop and say so.
    func interruptCapture() {
        guard activeID != nil else { return }
        teardown()
        failure = .interrupted
        onFailure?()
    }

    // MARK: Teardown

    private func teardown() {
        activeID = nil
        fallbackTask?.cancel()
        fallbackTask = nil
        rotationTask?.cancel()
        rotationTask = nil
        tapState?.setRequest(nil)
        request?.endAudio()
        recognitionTask?.cancel()
        request = nil
        recognitionTask = nil
        recognizer = nil
        if engine.isRunning { engine.stop() }
        if usedInput {
            if hasTap {
                engine.inputNode.removeTap(onBus: 0)
                hasTap = false
            }
            if engine.inputNode.isVoiceProcessingEnabled {
                try? engine.inputNode.setVoiceProcessingEnabled(false)
            }
            usedInput = false
        }
        tapState = nil
        if hasAudioSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            hasAudioSession = false
        }
        isListening = false
        isPreparing = false
        echoCancellationActive = false
        partialTranscript = ""
        latestText = ""
        finishing = false
        voiceActive = false
        companionSpeaking = false
        rapidFailures = 0
    }

    // MARK: Nonisolated helpers (called off the main actor)

    nonisolated private static func recognitionHandler(
        _ update: @escaping @Sendable (String?, Bool, Bool) -> Void
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            update(result?.bestTranscription.formattedString, result?.isFinal == true, error != nil)
        }
    }

    /// Built outside the main actor on purpose: AVAudioEngine calls it on the realtime audio thread.
    nonisolated private static func tapBlock(_ state: AmberDuplexTapState) -> AVAudioNodeTapBlock {
        { buffer, _ in
            state.process(buffer)
        }
    }

    /// Voice events are rare (start and end of speech), so hopping to the main actor from the audio thread is cheap.
    nonisolated private static func voiceForwarder(
        owner: AmberDuplexListener
    ) -> @Sendable (AmberVoiceActivityEvent) -> Void {
        { [weak owner] event in
            Task { @MainActor [weak owner] in
                owner?.handleVoice(event)
            }
        }
    }
}
