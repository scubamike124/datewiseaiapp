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
//
// Device-run fixes (hands-free loop stopped after the first reply on a real iPhone; the original code had no way to
// notice that capture had died): capture health is watched (engine stopped by a configuration change, category
// changed by someone else, no buffers arriving) and capture is restarted in place; the recognizer receives mono
// audio (voice processing can deliver several channels); an utterance whose end the energy detector never sees
// (steady noise above its threshold) is ended when the transcript stops changing; and every step is reported to
// the on-device diagnostic log (onDiag).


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
    private var lastBufferUptime: TimeInterval = 0
    private var bufferCount = 0
    private var lastDecibels: Float = -120
    private var windowMin: Float = 0
    private var windowMax: Float = -120
    private let onEvent: @Sendable (AmberVoiceActivityEvent) -> Void

    /// What the diagnostic log shows: buffers seen, the last level, the noise floor, whether voice is active.
    struct Snapshot: Equatable {
        var buffers: Int
        var lastBufferUptime: TimeInterval
        var decibels: Float
        var noiseFloorDB: Float
        var voiceActive: Bool
        /// Highest minus lowest level (dB) since the transcript last changed: near 0 for steady noise, large for speech.
        var levelSpreadDB: Float
    }

    /// Starts a new level window (the transcript just changed).
    func resetLevelWindow() {
        lock.lock()
        windowMin = lastDecibels
        windowMax = lastDecibels
        lock.unlock()
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return Snapshot(buffers: bufferCount, lastBufferUptime: lastBufferUptime, decibels: lastDecibels,
                        noiseFloorDB: detector.noiseFloorDB, voiceActive: detector.isVoiceActive,
                        levelSpreadDB: max(0, windowMax - windowMin))
    }

    /// The detector still reports voice but the transcript says the person stopped, or it never was speech: forget the
    /// voice state. The noise floor is kept (it is the pre-speech floor) unless `learnNoise`: voice with no words at
    /// all is steady noise, and its level then becomes the room's floor.
    func forceVoiceEnd(learnNoise: Bool) {
        lock.lock()
        detector.forceEnd(noiseDB: learnNoise ? lastDecibels - 3 : nil)
        lock.unlock()
    }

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
        lastBufferUptime = ProcessInfo.processInfo.systemUptime
        bufferCount += 1
        lastDecibels = decibels
        windowMin = min(windowMin, decibels)
        windowMax = max(windowMax, decibels)
        var event: AmberVoiceActivityEvent?
        if frames > 0, rate > 0 {
            event = detector.process(
                decibels: decibels, duration: Double(frames) / rate, companionSpeaking: companionSpeaking
            )
        }
        lock.unlock()
        target?.append(Self.recognizerBuffer(buffer))
        if let event { onEvent(event) }
    }

    /// The recognizer is given the first channel only: the voice-processing unit can deliver several channels
    /// (the processed voice first), which Speech does not accept as one stream.
    static func recognizerBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer {
        let frames = Int(buffer.frameLength)
        guard buffer.format.channelCount > 1, frames > 0, let channels = buffer.floatChannelData,
              let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32, sampleRate: buffer.format.sampleRate, channels: 1, interleaved: false
              ),
              let mono = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
              let target = mono.floatChannelData else { return buffer }
        mono.frameLength = buffer.frameLength
        for index in 0..<frames { target[0][index] = channels[0][index] }
        return mono
    }
}

/// When to end an utterance that the energy detector never ended. Pure, unit tested.
enum AmberEndOfTurn {
    /// The transcript has not changed this long (seconds) while the person is quiet or the audio is flat.
    static let stagnantSeconds: Double = 3
    /// Voice with no recognised words for this long (seconds) is steady noise.
    static let stuckVoiceSeconds: Double = 8
    /// A level this far above the pre-speech floor (dB) is clearly speech-like.
    static let speechLikeMarginDB: Float = 6
    /// Levels moving less than this (dB) across the window count as flat (steady noise, not speech).
    static let flatSpreadDB: Float = 6

    enum Decision: Equatable { case none, endTurn, endNoise }

    static func decide(
        voiceActive: Bool, finishing: Bool, companionSpeaking: Bool, hasText: Bool,
        secondsSinceTranscriptChange: Double, secondsVoiceActive: Double,
        levelDB: Float, noiseFloorDB: Float, levelSpreadDB: Float
    ) -> Decision {
        guard voiceActive, !finishing else { return .none }
        if !hasText { return secondsVoiceActive > stuckVoiceSeconds ? .endNoise : .none }
        // While the coach speaks, text is her own echo: never delivered as the person's turn this way.
        if companionSpeaking { return .none }
        guard secondsSinceTranscriptChange > stagnantSeconds else { return .none }
        let speechLike = levelDB > noiseFloorDB + speechLikeMarginDB
        let flat = levelSpreadDB < flatSpreadDB
        return (!speechLike || flat) ? .endTurn : .none
    }
}

/// How many times a dead capture is restarted. Pure, unit tested.
struct AmberRecoveryPolicy: Equatable {
    static let maxRecoveries = 6
    /// Two requests within this many seconds (the configuration-change notification and the watchdog) are one restart.
    static let coalesceSeconds: Double = 1

    enum Decision: Equatable { case restart, coalesced, giveUp }

    private(set) var count = 0
    private(set) var lastRestartUptime: Double = -1000

    mutating func request(now: Double) -> Decision {
        if now - lastRestartUptime < Self.coalesceSeconds { return .coalesced }
        lastRestartUptime = now
        count += 1
        return count > Self.maxRecoveries ? .giveUp : .restart
    }

    /// Audio is flowing again: a buffer arrived after the last restart.
    mutating func audioArrived(lastBufferUptime: Double) {
        if count > 0, lastBufferUptime > lastRestartUptime { count = 0 }
    }

    mutating func reset() { count = 0 }
}

/// Decides whether capture is still alive. Pure, so it is unit tested without a microphone.
enum AmberCaptureHealth {
    enum Action: Equatable { case none, restart }

    /// Longest time (seconds) without a captured buffer before the engine is treated as dead.
    static let stallSeconds: Double = 2

    /// `secondsSinceBuffer` counts from the last buffer, or from the (re)start when none has arrived since.
    static func action(engineRunning: Bool, categoryIsPlayAndRecord: Bool, secondsSinceBuffer: Double) -> Action {
        if !engineRunning || !categoryIsPlayAndRecord { return .restart }
        return secondsSinceBuffer > stallSeconds ? .restart : .none
    }
}

/// Continuous listening for a hands-free conversation: the microphone stays open, there is no push-to-talk, and the
/// voice-processing I/O unit cancels the companion's own voice from the input so the person can interrupt it.
/// Speech is recognised one utterance at a time; an utterance ends after a pause. Nothing is recorded or stored.
///
/// Static review only (as in AI LIVE): echo cancellation quality, route changes and recognizer behavior need a
/// device run.
@MainActor
final class AmberDuplexListener {
    enum Failure: Error, Equatable {
        case speechPermission
        case unsupported
        case interrupted
        /// A stop (cancel, background, screen lock, interruption) came before the start finished, or the app was not
        /// active when it was asked to start. Nothing is left running.
        case cancelled
    }

    /// Thrown inside a start when a checkpoint finds that a stop happened since the start began.
    private struct StartCancelled: Error { let tearDown: Bool }

    /// Decides whether a start may begin and whether each of its steps is still wanted (see AmberCaptureLifecycle).
    private var lifecycle = AmberCaptureLifecycle()
    /// Whether the operating system says the app is active with protected data available, read at the moment of the
    /// start. Set by the channel; defaults to true so the listener can be used without UIKit.
    var isAppActive: @MainActor () -> Bool = { true }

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
    /// One line of the on-device diagnostic log (nothing leaves the device).
    var onDiag: ((String) -> Void)?
    /// Extra text for the periodic status line (the coordinator's phase).
    var diagContext: (() -> String)?

    private var engine = AVAudioEngine()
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
    private var observers: [NSObjectProtocol] = []
    private var recovery = AmberRecoveryPolicy()
    private var captureStartedUptime: TimeInterval = 0
    private var lastPartialUptime: TimeInterval = 0
    private var voiceStartedUptime: TimeInterval = 0
    private var ticks = 0
    /// The engine's input node was touched. Never touch it otherwise: on a device without input hardware, asking
    /// for it can abort.
    private var usedInput = false

    private static let longestSegment: TimeInterval = 50
    private static let rapidFailureLimit = 5

    private func diag(_ line: String) { onDiag?(line) }

    private static func sessionSummary() -> String {
        let session = AVAudioSession.sharedInstance()
        let inputs = session.currentRoute.inputs.map { $0.portType.rawValue }.joined(separator: ",")
        let outputs = session.currentRoute.outputs.map { $0.portType.rawValue }.joined(separator: ",")
        return "session category=\(session.category.rawValue) mode=\(session.mode.rawValue) "
            + "options=\(session.categoryOptions.rawValue) sampleRate=\(Int(session.sampleRate)) "
            + "inputChannels=\(session.inputNumberOfChannels) in=[\(inputs)] out=[\(outputs)]"
    }

    /// What was heard so far in the utterance in progress (for tap-to-stop).
    var currentText: String { latestText.trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: Start and stop

    /// Starts capture for [localeIdentifier]. Speech permission is already asked for by DateWise (speech_to_text);
    /// it is only checked here.
    func start(localeIdentifier: String) async {
        let generation: Int
        switch lifecycle.requestStart(appActive: isAppActive()) {
        case .alreadyRunning:
            return
        case .refusedInactive:
            diag("start refused: the app is not active (backgrounded, locked or just left the foreground)")
            failure = .cancelled
            return
        case let .begin(token):
            generation = token
        }
        let id = UUID()
        activeID = id
        isPreparing = true
        failure = nil

        do {
            let authorization = SFSpeechRecognizer.authorizationStatus()
            diag("start locale=\(localeIdentifier) speechAuthorization=\(authorization.rawValue) (3 = authorized)")
            guard authorization == .authorized else {
                diag("start refused: speech recognition is not authorized")
                finishFailedStart(generation, .speechPermission)
                return
            }

            guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: localeIdentifier)),
                  recognizer.isAvailable else {
                diag("start refused: no available recognizer for \(localeIdentifier)")
                finishFailedStart(generation, .unsupported)
                return
            }
            diag("recognizer ok onDevice=\(recognizer.supportsOnDeviceRecognition)")
            try checkpoint(generation)
            try beginCapture(recognizer: recognizer, id: id, generation: generation)
        } catch let cancelled as StartCancelled {
            diag("start cancelled: a stop came first (tearDown=\(cancelled.tearDown))")
            if cancelled.tearDown {
                teardown()
                failure = .cancelled
            }
        } catch {
            diag("start failed: \(error.localizedDescription) (\((error as NSError).domain) \((error as NSError).code))")
            finishFailedStart(generation, .interrupted)
        }
    }

    /// A start ended without listening. If a stop already happened the result is "cancelled", whatever the cause.
    private func finishFailedStart(_ generation: Int, _ reason: Failure) {
        if lifecycle.startFailed(generation: generation) {
            teardown()
            failure = reason
        } else if lifecycle.phase == .idle {
            teardown()
            failure = .cancelled
        }
    }

    /// Throws when a stop happened since this start began. Call after every step that can take time or wait.
    private func checkpoint(_ generation: Int) throws {
        switch lifecycle.checkpoint(generation: generation) {
        case .proceed: return
        case .cancelledTearDown: throw StartCancelled(tearDown: true)
        case .cancelledSuperseded: throw StartCancelled(tearDown: false)
        }
    }

    func stop() {
        guard lifecycle.stop(.requested) == .tearDown else { return }
        teardown()
    }

    /// The app became active again (and protected data is available): a new start is accepted. Nothing starts by itself.
    func appBecameActive() { lifecycle.appBecameActive() }

    /// Tells the listener whether the companion is speaking, which selects the stricter barge-in rule and starts
    /// a fresh recognition segment so the companion's own words are not part of the next transcript.
    func setCompanionSpeaking(_ speaking: Bool) {
        tapState?.setCompanionSpeaking(speaking)
        guard speaking != companionSpeaking else { return }
        companionSpeaking = speaking
        if speaking, isListening, !finishing, !voiceActive { rotateSegment() }
    }

    // MARK: Capture

    /// Category and activation, also used to put the session back when someone else changed it.
    private func configureSession() throws {
        let session = AVAudioSession.sharedInstance()
        // Voice chat mode turns on the system's echo cancellation and gain control for the microphone, and keeps
        // the speaker route so the person can talk while the companion answers.
        try session.setCategory(.playAndRecord, mode: .voiceChat, options: [.defaultToSpeaker, .allowBluetooth])
        guard session.isInputAvailable else { throw Failure.interrupted }
        try session.setActive(true)
        hasAudioSession = true
    }

    /// (Re)installs the tap with the input's current format and starts the engine.
    private func startEngine(state: AmberDuplexTapState) throws {
        let input = engine.inputNode
        // The format must be read after voice processing is switched on: it changes the input format.
        let format = input.outputFormat(forBus: 0)
        diag("input format sampleRate=\(Int(format.sampleRate)) channels=\(format.channelCount) "
            + "voiceProcessing=\(input.isVoiceProcessingEnabled)")
        guard format.channelCount > 0, format.sampleRate > 0 else { throw Failure.interrupted }
        if hasTap {
            input.removeTap(onBus: 0)
            hasTap = false
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(state))
        hasTap = true
        engine.prepare()
        try engine.start()
        captureStartedUptime = ProcessInfo.processInfo.systemUptime
        diag("engine running=\(engine.isRunning)")
    }

    private func beginCapture(recognizer: SFSpeechRecognizer, id: UUID, generation: Int) throws {
        try configureSession()
        try checkpoint(generation)
        diag(Self.sessionSummary())

        usedInput = true
        let input = engine.inputNode
        var processed = false
        do {
            try input.setVoiceProcessingEnabled(true)
            processed = input.isVoiceProcessingEnabled
        } catch {
            diag("voice processing could not be enabled: \((error as NSError).code)")
            processed = false
        }
        if processed, #available(iOS 17.0, *) {
            // Do not lower other audio while the person speaks; the companion's voice is that audio.
            input.voiceProcessingOtherAudioDuckingConfiguration = AVAudioVoiceProcessingOtherAudioDuckingConfiguration(
                enableAdvancedDucking: false, duckingLevel: .min
            )
        }
        try checkpoint(generation)
        echoCancellationActive = processed

        self.recognizer = recognizer
        let state = AmberDuplexTapState(
            config: processed ? .echoCancelled : .unprocessed,
            onEvent: Self.voiceForwarder(owner: self)
        )
        state.setCompanionSpeaking(companionSpeaking)
        tapState = state

        beginSegment()
        try startEngine(state: state)
        // A stop that came while the engine was starting must not leave it running: the checkpoint throws and the
        // caller tears the engine, tap and audio session down.
        try checkpoint(generation)
        _ = lifecycle.startSucceeded(generation: generation)
        isListening = true
        isPreparing = false
        recovery.reset()
        observeEngine()
        startWatchdog(id: id)
        diag(Self.sessionSummary())
    }

    // MARK: Keeping capture alive

    /// The engine stops itself when the audio configuration changes (the coach's voice starting, a route change,
    /// voice processing settling) and nothing restarts it: capture then silently ends while the conversation
    /// looks active. These notifications and the watchdog put it back.
    private func observeEngine() {
        stopObservingEngine()
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.recoverCapture(reason: "engine configuration change") }
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.recoverCapture(reason: "media services reset", rebuild: true) }
        })
    }

    private func stopObservingEngine() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }

    /// Restarts capture in place: session, voice processing, tap and engine; the recognizer, the detector and the
    /// conversation are untouched.
    private func recoverCapture(reason: String, rebuild: Bool = false) {
        guard activeID != nil, isListening, let state = tapState else { return }
        switch recovery.request(now: ProcessInfo.processInfo.systemUptime) {
        case .coalesced:
            diag("capture recovery skipped (one restart already in progress): \(reason)")
            return
        case .giveUp:
            diag("capture could not be recovered: ending")
            lifecycle.stop(.failure)
            teardown()
            failure = .interrupted
            onFailure?()
            return
        case .restart:
            break
        }
        diag("capture recovery #\(recovery.count): \(reason); engineRunning=\(engine.isRunning)")
        do {
            if engine.isRunning { engine.stop() }
            if rebuild {
                // After a media services reset the old engine and its nodes are invalid: build new ones.
                if hasTap { engine.inputNode.removeTap(onBus: 0) }
                hasTap = false
                engine = AVAudioEngine()
                observeEngine()
            }
            try configureSession()
            let input = engine.inputNode
            if echoCancellationActive, !input.isVoiceProcessingEnabled {
                try? input.setVoiceProcessingEnabled(true)
            }
            try startEngine(state: state)
            diag(Self.sessionSummary())
        } catch {
            diag("capture recovery failed: \(error.localizedDescription); the watchdog tries again")
        }
    }

    private func startWatchdog(id: UUID) {
        rotationTask?.cancel()
        lastPartialUptime = ProcessInfo.processInfo.systemUptime
        rotationTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled, let self, self.activeID == id else { return }
                self.watchdogTick()
            }
        }
    }

    private func watchdogTick() {
        guard activeID != nil, isListening else { return }
        let now = ProcessInfo.processInfo.systemUptime
        ticks += 1
        let snapshot = tapState?.snapshot()
        let lastAudio = max(snapshot?.lastBufferUptime ?? 0, captureStartedUptime)

        // Capture alive?
        let action = AmberCaptureHealth.action(
            engineRunning: engine.isRunning,
            categoryIsPlayAndRecord: AVAudioSession.sharedInstance().category == .playAndRecord,
            secondsSinceBuffer: now - lastAudio
        )
        if action == .restart {
            recoverCapture(reason: "watchdog: engineRunning=\(engine.isRunning) "
                + "category=\(AVAudioSession.sharedInstance().category.rawValue) silentFor=\(String(format: "%.1f", now - lastAudio))s")
        }
        recovery.audioArrived(lastBufferUptime: snapshot?.lastBufferUptime ?? 0)

        // An utterance the energy detector never ended.
        if let snapshot {
            let decision = AmberEndOfTurn.decide(
                voiceActive: voiceActive, finishing: finishing, companionSpeaking: companionSpeaking,
                hasText: !latestText.isEmpty, secondsSinceTranscriptChange: now - lastPartialUptime,
                secondsVoiceActive: now - voiceStartedUptime, levelDB: snapshot.decibels,
                noiseFloorDB: snapshot.noiseFloorDB, levelSpreadDB: snapshot.levelSpreadDB
            )
            if decision != .none {
                diag("end of turn by rule: \(decision) level=\(Int(snapshot.decibels)) dB floor=\(Int(snapshot.noiseFloorDB)) dB "
                    + "spread=\(Int(snapshot.levelSpreadDB)) dB")
                tapState?.forceVoiceEnd(learnNoise: decision == .endNoise)
                handleVoice(.voiceEnded)
            }
        }

        // Age of the recognition task: on-device tasks do not run forever; start a new one while the person is quiet.
        if now - segmentStartedAt > Self.longestSegment, !finishing, !voiceActive { rotateSegment() }

        if ticks % 2 == 0, let snapshot {
            diag("status engine=\(engine.isRunning) buffers=\(snapshot.buffers) level=\(Int(snapshot.decibels)) dB "
                + "floor=\(Int(snapshot.noiseFloorDB)) dB voice=\(snapshot.voiceActive) companion=\(companionSpeaking) "
                + "text=\(latestText.count) chars \(diagContext?() ?? "")")
        }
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

    // MARK: Events

    private func handleVoice(_ event: AmberVoiceActivityEvent) {
        guard activeID != nil, isListening else { return }
        switch event {
        case .voiceStarted:
            voiceActive = true
            let now = ProcessInfo.processInfo.systemUptime
            voiceStartedUptime = now
            lastPartialUptime = now
            tapState?.resetLevelWindow()
            diag("speech start (companionSpeaking=\(companionSpeaking))")
            onVoiceEvent?(event)
        case .voiceEnded:
            voiceActive = false
            diag("speech end, text=\(latestText.count) chars")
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
            lastPartialUptime = ProcessInfo.processInfo.systemUptime
            tapState?.resetLevelWindow()
            partialTranscript = text
            // Only the person's words are shown: not what leaks in while the companion talks and nobody has
            // started speaking.
            if voiceActive || !companionSpeaking { onPartial?(text) }
        }
        guard isFinal || failed else { return }
        diag("recognizer \(isFinal ? "final" : "failed") text=\(latestText.count) chars")
        if failed, latestText.isEmpty {
            // A recognizer that keeps failing straight away would otherwise restart in a tight loop.
            if ProcessInfo.processInfo.systemUptime - segmentStartedAt < 1 { rapidFailures += 1 } else { rapidFailures = 0 }
            if rapidFailures >= Self.rapidFailureLimit {
                lifecycle.stop(.failure)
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
        diag("utterance delivered: \(text.count) chars")
        discardSegment()
        beginSegment()
        onUtterance?(text)
    }

    /// The audio route or session was lost (call, Siri, unplugged headphones, background): stop and say so.
    func interruptCapture(reason: AmberCaptureLifecycle.StopReason = .interruption) {
        // Always recorded, even when nothing is running: it invalidates a start that is in flight or queued, and the
        // screen-lock / background reasons refuse new starts until the app is active again.
        guard lifecycle.stop(reason) == .tearDown else { return }
        diag("capture interrupted (\(reason): route lost, call, Siri, lock or background)")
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
        stopObservingEngine()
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
