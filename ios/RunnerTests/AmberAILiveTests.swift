// The first three classes are ported unchanged (apart from the module import) from AI LIVE: scubamike124/amber-chat-ios @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// Tests/AmberTurnTakingTests.swift, AmberVoiceActivityTests.swift, AmberSpeechQueueTests.swift. Pure logic, no audio.
import AVFoundation
import XCTest
@testable import Runner


/// Turn-taking and barge-in rules of the hands-free conversation (pure state machine, no audio).
final class AmberTurnTakingTests: XCTestCase {
    private func listening() -> AmberTurnMachine {
        var machine = AmberTurnMachine()
        XCTAssertEqual(machine.handle(.begin), [.startListening])
        return machine
    }

    /// Drives a machine to `.speaking` and returns it with the turn number of the reply.
    private func speaking(saying text: String = "hello") -> (AmberTurnMachine, Int) {
        var machine = listening()
        machine.handle(.userVoiceDetected)
        let effects = machine.handle(.userUtterance(text))
        guard case let .submit(_, turn, _)? = effects.first else {
            XCTFail("expected a submit effect")
            return (machine, 0)
        }
        machine.handle(.replyStarted(turn: turn))
        XCTAssertEqual(machine.phase, .speaking)
        return (machine, turn)
    }

    func testStartsOffAndBeginListensWithoutAButton() {
        var machine = AmberTurnMachine()
        XCTAssertEqual(machine.phase, .off)
        XCTAssertFalse(machine.isActive)
        XCTAssertEqual(machine.handle(.begin), [.startListening])
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertEqual(machine.handle(.begin), [], "a second begin changes nothing")
    }

    func testNormalTurnListeningToSpeakingAndBack() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.userVoiceDetected), [])
        XCTAssertEqual(machine.phase, .userSpeaking)
        let effects = machine.handle(.userUtterance("  what is the weather like  "))
        XCTAssertEqual(machine.phase, .thinking)
        XCTAssertEqual(effects, [.submit(text: "what is the weather like", turn: machine.turn, interruptedReply: false)])
        XCTAssertTrue(machine.companionIsSpeaking, "the stricter barge-in rule applies while a reply is pending")
        XCTAssertEqual(machine.handle(.replyStarted(turn: machine.turn)), [])
        XCTAssertEqual(machine.phase, .speaking)
        XCTAssertEqual(machine.handle(.replyFinished(turn: machine.turn)), [])
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertFalse(machine.companionIsSpeaking)
    }

    func testBargeInWhileSpeakingCancelsAtOnceAndMarksTheNextTurnAsInterrupting() {
        var (machine, reply) = speaking()
        let before = machine.turn
        XCTAssertEqual(machine.handle(.userVoiceDetected), [.cancelReply])
        XCTAssertEqual(machine.phase, .userSpeaking)
        XCTAssertGreaterThan(machine.turn, before)
        // Late events from the cancelled reply are ignored.
        XCTAssertEqual(machine.handle(.replyFinished(turn: reply)), [])
        XCTAssertEqual(machine.phase, .userSpeaking)
        reply = machine.turn
        let effects = machine.handle(.userUtterance("wait, actually make it Friday"))
        XCTAssertEqual(effects, [.submit(text: "wait, actually make it Friday", turn: machine.turn, interruptedReply: true)])
        XCTAssertGreaterThan(machine.turn, reply)
        // The flag is consumed by that turn.
        machine.handle(.replyStarted(turn: machine.turn))
        machine.handle(.replyFinished(turn: machine.turn))
        machine.handle(.userVoiceDetected)
        XCTAssertEqual(machine.handle(.userUtterance("thanks")),
                       [.submit(text: "thanks", turn: machine.turn, interruptedReply: false)])
    }

    func testBargeInWhileThinkingCancelsThePendingReply() {
        var machine = listening()
        machine.handle(.userVoiceDetected)
        machine.handle(.userUtterance("tell me a story"))
        let pendingTurn = machine.turn
        XCTAssertEqual(machine.phase, .thinking)
        XCTAssertEqual(machine.handle(.userVoiceDetected), [.cancelReply])
        XCTAssertEqual(machine.phase, .userSpeaking)
        // The first chunk of the cancelled reply arrives late: it must not start speaking.
        XCTAssertEqual(machine.handle(.replyStarted(turn: pendingTurn)), [])
        XCTAssertEqual(machine.phase, .userSpeaking)
    }

    func testAnUtteranceWithNoTextReturnsToListeningAndRemembersACutReply() {
        var (machine, _) = speaking()
        XCTAssertEqual(machine.handle(.userVoiceDetected), [.cancelReply])
        XCTAssertEqual(machine.handle(.userUtterance("   ")), [])
        XCTAssertEqual(machine.phase, .listening)
        machine.handle(.userVoiceDetected)
        XCTAssertEqual(machine.handle(.userUtterance("sorry, go on")),
                       [.submit(text: "sorry, go on", turn: machine.turn, interruptedReply: true)])
    }

    func testAnEmptyUtteranceWhileListeningChangesNothingElse() {
        var machine = listening()
        machine.handle(.userVoiceDetected)
        XCTAssertEqual(machine.handle(.userUtterance("")), [])
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertEqual(machine.handle(.userUtterance("")), [], "empty text in listening is ignored")
    }

    func testAnUtteranceWithoutAVoiceEventWhileSpeakingIsStillABargeIn() {
        var (machine, _) = speaking()
        let effects = machine.handle(.userUtterance("stop please"))
        XCTAssertEqual(effects.first, .cancelReply)
        XCTAssertEqual(effects.last, .submit(text: "stop please", turn: machine.turn, interruptedReply: true))
        XCTAssertEqual(machine.phase, .thinking)
        // Empty text while speaking (the companion's own echo, for example) is ignored.
        var other = speaking().0
        XCTAssertEqual(other.handle(.userUtterance("")), [])
        XCTAssertEqual(other.phase, .speaking)
    }

    func testStaleReplyEventsAreIgnored() {
        var (machine, reply) = speaking()
        XCTAssertEqual(machine.handle(.replyFinished(turn: reply + 5)), [])
        XCTAssertEqual(machine.phase, .speaking)
        XCTAssertEqual(machine.handle(.replyFailed(turn: reply - 1)), [])
        XCTAssertEqual(machine.phase, .speaking)
        machine.handle(.replyFailed(turn: reply))
        XCTAssertEqual(machine.phase, .listening)
    }

    func testReplyEventsOutsideThinkingOrSpeakingAreIgnored() {
        var machine = listening()
        XCTAssertEqual(machine.handle(.replyStarted(turn: machine.turn)), [])
        XCTAssertEqual(machine.handle(.replyFinished(turn: machine.turn)), [])
        XCTAssertEqual(machine.phase, .listening)
    }

    func testMuteStopsListeningAndSpeechAtOnceAndUnmuteResumes() {
        var (machine, reply) = speaking()
        XCTAssertEqual(machine.handle(.setMuted(true)), [.cancelReply, .stopListening])
        XCTAssertEqual(machine.phase, .muted)
        XCTAssertEqual(machine.handle(.replyFinished(turn: reply)), [])
        XCTAssertEqual(machine.phase, .muted)
        XCTAssertEqual(machine.handle(.userVoiceDetected), [])
        XCTAssertEqual(machine.handle(.userUtterance("hello")), [])
        XCTAssertEqual(machine.handle(.setMuted(true)), [], "muting twice changes nothing")
        XCTAssertEqual(machine.handle(.setMuted(false)), [.startListening])
        XCTAssertEqual(machine.phase, .listening)
        XCTAssertEqual(machine.handle(.setMuted(false)), [])
    }

    func testMuteWhileOffDoesNothing() {
        var machine = AmberTurnMachine()
        XCTAssertEqual(machine.handle(.setMuted(true)), [])
        XCTAssertEqual(machine.phase, .off)
    }

    func testEndStopsEverythingAndLateEventsAreIgnored() {
        var (machine, reply) = speaking()
        XCTAssertEqual(machine.handle(.end), [.cancelReply, .stopListening])
        XCTAssertEqual(machine.phase, .off)
        XCTAssertEqual(machine.handle(.replyFinished(turn: reply)), [])
        XCTAssertEqual(machine.handle(.userVoiceDetected), [])
        XCTAssertEqual(machine.handle(.userUtterance("hello")), [])
        XCTAssertEqual(machine.handle(.end), [])
        XCTAssertEqual(machine.phase, .off)
    }

    func testTurnNumbersOnlyIncrease() {
        var machine = listening()
        var last = machine.turn
        for text in ["one", "two", "three"] {
            machine.handle(.userVoiceDetected)
            machine.handle(.userUtterance(text))
            XCTAssertGreaterThan(machine.turn, last)
            last = machine.turn
            machine.handle(.userVoiceDetected)
            XCTAssertGreaterThan(machine.turn, last, "a barge-in during thinking bumps the turn")
            last = machine.turn
            machine.handle(.userUtterance(""))
        }
    }

    func testBeginAfterEndStartsAgainCleanly() {
        var (machine, _) = speaking()
        machine.handle(.end)
        XCTAssertEqual(machine.handle(.begin), [.startListening])
        machine.handle(.userVoiceDetected)
        XCTAssertEqual(machine.handle(.userUtterance("hi")),
                       [.submit(text: "hi", turn: machine.turn, interruptedReply: false)])
    }
}


/// Voice activity detection and the barge-in rule (pure, fed synthetic levels; no microphone).
final class AmberVoiceActivityTests: XCTestCase {
    private let step = 0.02

    @discardableResult
    private func feed(
        _ detector: inout AmberVoiceActivityDetector, db: Float, seconds: Double, companion: Bool = false
    ) -> [AmberVoiceActivityEvent] {
        var events: [AmberVoiceActivityEvent] = []
        for _ in 0..<Int((seconds / step).rounded()) {
            if let event = detector.process(decibels: db, duration: step, companionSpeaking: companion) {
                events.append(event)
            }
        }
        return events
    }

    func testQuietRoomProducesNoEventsAndTheFloorFollowsIt() {
        var detector = AmberVoiceActivityDetector()
        XCTAssertEqual(feed(&detector, db: -70, seconds: 3), [])
        XCTAssertEqual(detector.noiseFloorDB, -70, accuracy: 0.01)
    }

    func testSpeechStartsAndEndsAfterTheConfiguredSilence() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        XCTAssertEqual(feed(&detector, db: -25, seconds: 0.6), [.voiceStarted(duringCompanionSpeech: false)])
        XCTAssertTrue(detector.isVoiceActive)
        // A short pause inside the utterance does not end it.
        XCTAssertEqual(feed(&detector, db: -70, seconds: 0.5), [])
        XCTAssertEqual(feed(&detector, db: -25, seconds: 0.4), [])
        XCTAssertEqual(feed(&detector, db: -70, seconds: 1.4), [.voiceEnded])
        XCTAssertFalse(detector.isVoiceActive)
    }

    func testABriefBlipIsNotSpeech() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        XCTAssertEqual(feed(&detector, db: -20, seconds: 0.06), [])
        XCTAssertEqual(feed(&detector, db: -70, seconds: 1), [])
        XCTAssertFalse(detector.isVoiceActive)
    }

    func testBargeInIsReportedAsDuringCompanionSpeech() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        feed(&detector, db: -70, seconds: 1, companion: true)
        XCTAssertEqual(feed(&detector, db: -25, seconds: 0.6, companion: true),
                       [.voiceStarted(duringCompanionSpeech: true)])
    }

    func testMicrophoneIsIgnoredWhileEchoCancellationSettlesAtTheStartOfCompanionSpeech() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        var firstEventFrame: Int?
        for frame in 0..<100 where firstEventFrame == nil {
            if detector.process(decibels: -25, duration: step, companionSpeaking: true) != nil {
                firstEventFrame = frame
            }
        }
        guard let frame = firstEventFrame else {
            XCTFail("loud speech should barge in once the grace period has passed")
            return
        }
        // Nothing counts during the 0.25 s grace; then 0.18 s of voice is needed while the companion speaks.
        XCTAssertGreaterThanOrEqual(frame, Int(0.25 / step))
        XCTAssertLessThanOrEqual(frame, 30)
    }

    func testBargeInIsPromptOnceGraceHasPassed() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        feed(&detector, db: -70, seconds: 1, companion: true)
        var frames = 0
        var started = false
        while frames < 100, !started {
            started = detector.process(decibels: -25, duration: step, companionSpeaking: true) != nil
            frames += 1
        }
        XCTAssertTrue(started)
        // Needs 0.12 + 0.06 s of voice: about nine 20 ms frames. Promptly means well under half a second.
        XCTAssertLessThanOrEqual(Double(frames) * step, 0.3)
    }

    func testWithoutEchoCancellationALeakedVoiceNeedsToBeLouderToInterrupt() {
        var processed = AmberVoiceActivityDetector(config: .echoCancelled)
        var raw = AmberVoiceActivityDetector(config: .unprocessed)
        feed(&processed, db: -70, seconds: 2)
        feed(&raw, db: -70, seconds: 2)
        feed(&processed, db: -70, seconds: 1, companion: true)
        feed(&raw, db: -70, seconds: 1, companion: true)
        // -48 dBFS is a quiet voice (or leaked playback). With echo cancellation it interrupts; without it, no.
        XCTAssertFalse(feed(&processed, db: -48, seconds: 0.8, companion: true).isEmpty)
        XCTAssertTrue(feed(&raw, db: -48, seconds: 0.8, companion: true).isEmpty)
        XCTAssertFalse(feed(&raw, db: -25, seconds: 0.8, companion: true).isEmpty)
    }

    func testFloorAdaptsToSteadyNoiseAndSpeechIsRelativeToIt() {
        var detector = AmberVoiceActivityDetector()
        XCTAssertEqual(feed(&detector, db: -52, seconds: 10), [])
        XCTAssertEqual(detector.noiseFloorDB, -52, accuracy: 0.5)
        // -45 dB is above the absolute floor but within 12 dB of this room's noise: not speech.
        XCTAssertEqual(feed(&detector, db: -45, seconds: 1), [])
        XCTAssertEqual(feed(&detector, db: -30, seconds: 0.6), [.voiceStarted(duringCompanionSpeech: false)])
    }

    func testTheCompanionsOwnVoiceDoesNotRaiseTheNoiseFloor() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 3)
        let floor = detector.noiseFloorDB
        XCTAssertEqual(feed(&detector, db: -52, seconds: 6, companion: true), [])
        XCTAssertEqual(detector.noiseFloorDB, floor, accuracy: 0.001)
    }

    func testInvalidInputIsIgnoredSafely() {
        var detector = AmberVoiceActivityDetector()
        XCTAssertNil(detector.process(decibels: -20, duration: 0, companionSpeaking: false))
        XCTAssertNil(detector.process(decibels: -20, duration: -1, companionSpeaking: false))
        XCTAssertNil(detector.process(decibels: -20, duration: .nan, companionSpeaking: false))
        XCTAssertNil(detector.process(decibels: .nan, duration: step, companionSpeaking: false))
        XCTAssertNil(detector.process(decibels: .infinity, duration: step, companionSpeaking: true))
    }

    func testDecibelConversion() {
        XCTAssertEqual(AmberVoiceActivityDetector.decibels(amplitude: 1), 0, accuracy: 0.001)
        XCTAssertEqual(AmberVoiceActivityDetector.decibels(amplitude: 0.1), -20, accuracy: 0.001)
        XCTAssertEqual(AmberVoiceActivityDetector.decibels(amplitude: 0), -120)
        XCTAssertEqual(AmberVoiceActivityDetector.decibels(amplitude: .nan), -120)
    }

    func testResetForgetsEverything() {
        var detector = AmberVoiceActivityDetector()
        feed(&detector, db: -70, seconds: 2)
        feed(&detector, db: -25, seconds: 0.6)
        XCTAssertTrue(detector.isVoiceActive)
        detector.reset()
        XCTAssertFalse(detector.isVoiceActive)
        XCTAssertEqual(detector.noiseFloorDB, AmberVoiceActivityConfig().initialNoiseFloorDB)
    }
}


/// Cancellation bookkeeping for streamed speech: what was heard, what was playing, what never started.
final class AmberSpeechQueueTests: XCTestCase {
    func testCancelReportsHeardPlayingAndUnspokenChunks() {
        var queue = AmberSpeechQueue()
        let a = queue.enqueue("First.")
        let b = queue.enqueue("Second.")
        _ = queue.enqueue("Third.")
        _ = queue.enqueue("Fourth.")
        queue.didStart(a)
        queue.didFinish(a)
        queue.didStart(b)
        XCTAssertEqual(queue.outstanding, 3)
        let report = queue.cancel()
        XCTAssertEqual(report.spoken, ["First."])
        XCTAssertEqual(report.partial, "Second.")
        XCTAssertEqual(report.unspoken, ["Third.", "Fourth."])
        XCTAssertTrue(report.wasCut)
        XCTAssertEqual(report.heardText, "First. Second.…")
        XCTAssertEqual(report.notHeardText, "Third. Fourth.")
        XCTAssertTrue(queue.isIdle)
    }

    func testCancelWithNothingOutstandingIsNotACut() {
        var queue = AmberSpeechQueue()
        let a = queue.enqueue("Only.")
        queue.didStart(a)
        queue.didFinish(a)
        XCTAssertTrue(queue.isIdle)
        let report = queue.cancel()
        XCTAssertFalse(report.wasCut)
        XCTAssertNil(report.contextNote(isSpanish: false))
        var empty = AmberSpeechQueue()
        XCTAssertNil(empty.cancel().contextNote(isSpanish: true))
    }

    func testStartingAChunkMarksSkippedEarlierOnesAsPlayed() {
        var queue = AmberSpeechQueue()
        _ = queue.enqueue("One.")
        _ = queue.enqueue("Two.")
        let c = queue.enqueue("Three.")
        queue.didStart(c)
        let report = queue.cancel()
        XCTAssertEqual(report.spoken, ["One.", "Two."])
        XCTAssertEqual(report.partial, "Three.")
    }

    func testFinishWithoutStartCountsAsHeard() {
        var queue = AmberSpeechQueue()
        let a = queue.enqueue("One.")
        _ = queue.enqueue("Two.")
        queue.didFinish(a)
        XCTAssertEqual(queue.outstanding, 1)
        XCTAssertEqual(queue.cancel().spoken, ["One."])
    }

    func testTagsKeepIncreasingSoALateCallbackForACancelledChunkIsIgnored() {
        var queue = AmberSpeechQueue()
        let old = queue.enqueue("Old.")
        queue.didStart(old)
        _ = queue.cancel()
        queue.beginReply()
        let fresh = queue.enqueue("Fresh.")
        XCTAssertGreaterThan(fresh, old)
        queue.didFinish(old)
        queue.didStart(old)
        XCTAssertEqual(queue.outstanding, 1)
        XCTAssertNil(queue.current)
        queue.didStart(fresh)
        XCTAssertEqual(queue.current?.text, "Fresh.")
    }

    func testContextNoteInBothLanguagesAndCapped() {
        let report = AmberInterruptedReply(spoken: ["Hello there."], partial: "How are", unspoken: ["Anything else?"])
        let english = report.contextNote(isSpanish: false) ?? ""
        XCTAssertTrue(english.contains("interrupted"))
        XCTAssertTrue(english.contains("Hello there. How are…"))
        XCTAssertTrue(english.contains("Anything else?"))
        let spanish = report.contextNote(isSpanish: true) ?? ""
        XCTAssertTrue(spanish.contains("interrumpió"))
        XCTAssertTrue(spanish.contains("Anything else?"))

        let long = AmberInterruptedReply(
            spoken: [String(repeating: "a", count: 2_000)], partial: nil,
            unspoken: [String(repeating: "b", count: 2_000)]
        )
        let note = long.contextNote(isSpanish: false) ?? ""
        XCTAssertLessThan(note.count, AmberInterruptedReply.maximumHeardCharacters
                          + AmberInterruptedReply.maximumNotHeardCharacters + 200)
    }

    func testAnInterruptionBeforeAnythingWasSpokenStillCarriesWhatWasPlanned() {
        var queue = AmberSpeechQueue()
        _ = queue.enqueue("Never started.")
        let report = queue.cancel()
        XCTAssertTrue(report.wasCut)
        XCTAssertEqual(report.heardText, "")
        let note = report.contextNote(isSpanish: false) ?? ""
        XCTAssertFalse(note.contains("They heard"))
        XCTAssertTrue(note.contains("Never started."))
    }
}


// MARK: - Hands-free coordinator and duplex listener

// Adapted from AI LIVE: scubamike124/amber-chat-ios @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// Tests/AmberHandsFreeConversationTests.swift. The same cases that apply to the coordinator DateWise kept
// (begin, listener failure, turn submission, barge-in, noise-only interruption, end). Left out, because the
// code they covered is not in DateWise: the speaker/sentence-chunking cases, mute and interrupt(). The fake
// listener implements AmberHandsFreeListening; the reply events come in as replyStarted/Finished/Failed calls.

@MainActor
private final class FakeListener: AmberHandsFreeListening {
    var onVoiceEvent: ((AmberVoiceActivityEvent) -> Void)?
    var onUtterance: ((String) -> Void)?
    var onPartial: ((String) -> Void)?
    var onEchoCancellationChange: ((Bool) -> Void)?
    var onFailure: (() -> Void)?
    var currentText = ""
    var hasFailed = false
    var failOnStart = false
    private(set) var startCount = 0
    private(set) var stopCount = 0
    private(set) var companionSpeaking = false
    private(set) var locales: [String] = []

    func start(localeIdentifier: String) async {
        startCount += 1
        locales.append(localeIdentifier)
        hasFailed = failOnStart
    }

    func stop() { stopCount += 1 }
    func setCompanionSpeaking(_ speaking: Bool) { companionSpeaking = speaking }
}

@MainActor
final class AmberHandsFreeConversationTests: XCTestCase {
    private let listener = FakeListener()
    private var turnStarts: [Bool] = []
    private var finals: [(text: String, turn: Int, interrupted: Bool)] = []
    private var partials: [String] = []
    private var failures = 0

    private func makeConversation() -> AmberHandsFreeConversation {
        let conversation = AmberHandsFreeConversation(listener: listener)
        conversation.onTurnStart = { [self] interrupted in turnStarts.append(interrupted) }
        conversation.onFinal = { [self] text, turn, interrupted in finals.append((text, turn, interrupted)) }
        conversation.onPartial = { [self] text in partials.append(text) }
        conversation.onFailure = { [self] in failures += 1 }
        return conversation
    }

    private func startedConversation() async -> AmberHandsFreeConversation {
        let conversation = makeConversation()
        let started = await conversation.begin(localeIdentifier: "en-US")
        XCTAssertTrue(started)
        return conversation
    }

    private func say(_ text: String) {
        listener.onVoiceEvent?(.voiceStarted(duringCompanionSpeech: false))
        listener.onUtterance?(text)
    }

    func testBeginStartsContinuousListeningWithNoButton() async {
        let conversation = await startedConversation()
        XCTAssertEqual(listener.startCount, 1)
        XCTAssertEqual(listener.locales, ["en-US"])
        XCTAssertTrue(conversation.isActive)
        XCTAssertFalse(listener.companionSpeaking)
    }

    func testBeginWhileActiveIsRefused() async {
        let conversation = await startedConversation()
        let again = await conversation.begin(localeIdentifier: "en-US")
        XCTAssertFalse(again)
        XCTAssertEqual(listener.startCount, 1, "one microphone engine only")
    }

    func testAListenerThatCannotStartEndsTheConversationAndReportsFalse() async {
        listener.failOnStart = true
        let conversation = makeConversation()
        let started = await conversation.begin(localeIdentifier: "es-MX")
        XCTAssertFalse(started)
        XCTAssertFalse(conversation.isActive)
        XCTAssertGreaterThanOrEqual(listener.stopCount, 1, "capture is stopped, not left half open")
    }

    func testAFinishedUtteranceBecomesTheNextTurnAndTheCompanionIsMarkedSpeaking() async {
        let conversation = await startedConversation()
        say("Tell me a story")
        XCTAssertEqual(turnStarts, [false], "plain voice start, not a barge-in")
        XCTAssertEqual(finals.map(\.text), ["Tell me a story"])
        XCTAssertEqual(finals.map(\.turn), [1])
        XCTAssertEqual(finals.map(\.interrupted), [false])
        XCTAssertTrue(listener.companionSpeaking, "the stricter barge-in rule applies while a reply is pending")
        conversation.replyStarted(turn: 1)
        XCTAssertTrue(listener.companionSpeaking)
        conversation.replyFinished(turn: 1)
        XCTAssertFalse(listener.companionSpeaking, "the reply is over: listening resumes at the normal threshold")
        XCTAssertTrue(conversation.isActive)
    }

    func testAFailedReplyReturnsToListening() async {
        let conversation = await startedConversation()
        say("Hello")
        XCTAssertTrue(listener.companionSpeaking)
        conversation.replyFailed(turn: 1)
        XCTAssertFalse(listener.companionSpeaking)
        say("Hello again")
        XCTAssertEqual(finals.map(\.turn), [1, 2])
        XCTAssertEqual(finals.map(\.interrupted), [false, false])
    }

    /// The owner's device run: one start, then several spoken turns with no further start (no tap) between them.
    func testSeveralTurnsRunOnOneStartWithoutAnyFurtherStart() async {
        let conversation = await startedConversation()
        for turn in 1...4 {
            say("Question \(turn)")
            XCTAssertEqual(finals.last?.text, "Question \(turn)")
            conversation.replyStarted(turn: finals.last!.turn)
            XCTAssertTrue(listener.companionSpeaking)
            conversation.replyFinished(turn: finals.last!.turn)
            XCTAssertFalse(listener.companionSpeaking, "back to listening after every reply")
            XCTAssertTrue(conversation.isActive)
        }
        XCTAssertEqual(finals.count, 4)
        XCTAssertEqual(listener.startCount, 1, "the microphone was started once for the whole conversation")
        XCTAssertEqual(listener.stopCount, 0, "and never stopped between turns")
        XCTAssertEqual(conversation.statusText, "phase=listening turn=4")
    }

    func testBargeInCancelsTheReplyAtOnceAndTheNextTurnIsFlaggedInterrupted() async {
        let conversation = await startedConversation()
        say("Tell me a story")
        conversation.replyStarted(turn: 1)
        XCTAssertTrue(listener.companionSpeaking)

        // The person talks over the companion.
        listener.onVoiceEvent?(.voiceStarted(duringCompanionSpeech: true))
        XCTAssertEqual(turnStarts, [false, true], "the second start cut the reply short")
        XCTAssertFalse(listener.companionSpeaking, "the barge-in rule relaxes: the person is the one speaking")

        // Late callbacks for the cancelled reply (turn 1) change nothing.
        conversation.replyFinished(turn: 1)
        conversation.replyFailed(turn: 1)
        XCTAssertFalse(listener.companionSpeaking)

        listener.onUtterance?("What was the fox called?")
        XCTAssertEqual(finals.last?.text, "What was the fox called?")
        XCTAssertEqual(finals.last?.turn, 3, "the cancellation bumped the turn number")
        XCTAssertEqual(finals.last?.interrupted, true)
        // And the next one is a normal turn again.
        conversation.replyFinished(turn: 3)
        say("Thanks")
        XCTAssertEqual(finals.last?.interrupted, false)
    }

    func testANoiseOnlyInterruptionReturnsToListeningAndIsRemembered() async {
        let conversation = await startedConversation()
        say("Plan my day")
        conversation.replyStarted(turn: 1)
        listener.onVoiceEvent?(.voiceStarted(duringCompanionSpeech: true))
        listener.onUtterance?("")
        XCTAssertEqual(finals.count, 1, "an empty utterance is never submitted")
        XCTAssertTrue(conversation.isActive)
        XCTAssertFalse(listener.companionSpeaking)
        listener.onUtterance?("  ")
        XCTAssertEqual(finals.count, 1)
        say("What about tomorrow?")
        XCTAssertEqual(finals.last?.interrupted, true, "the cut-off reply is remembered for the next real utterance")
    }

    func testEndStopsTheListenerAndLateEventsAreIgnored() async {
        let conversation = await startedConversation()
        say("Plan my day")
        let stops = listener.stopCount
        conversation.end()
        XCTAssertFalse(conversation.isActive)
        XCTAssertEqual(listener.stopCount, stops + 1)
        XCTAssertFalse(listener.companionSpeaking)
        let submitted = finals.count
        conversation.replyFinished(turn: 1)
        listener.onVoiceEvent?(.voiceStarted(duringCompanionSpeech: false))
        listener.onUtterance?("Anything")
        XCTAssertEqual(finals.count, submitted, "nothing is submitted after the conversation ended")
        XCTAssertFalse(conversation.isActive)
    }

    func testAListenerFailureMidConversationEndsItAndIsReported() async {
        let conversation = await startedConversation()
        listener.onFailure?()
        XCTAssertFalse(conversation.isActive)
        XCTAssertEqual(failures, 1)
        let again = await conversation.begin(localeIdentifier: "en-US")
        XCTAssertTrue(again, "the person can start again")
        XCTAssertEqual(listener.startCount, 2)
    }

    func testPartialsAndEchoCancellationAreForwardedAndCurrentTextComesFromTheListener() async {
        var echo: [Bool] = []
        let conversation = await startedConversation()
        conversation.onEchoCancellation = { echo.append($0) }
        listener.onPartial?("How do I")
        listener.onEchoCancellationChange?(true)
        listener.currentText = "How do I open"
        XCTAssertEqual(partials, ["How do I"])
        XCTAssertEqual(echo, [true])
        XCTAssertEqual(conversation.currentText, "How do I open")
    }
}

/// Collects voice events from the tap state, which reports them from the audio thread.
private final class TapEvents: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [AmberVoiceActivityEvent] = []
    func add(_ event: AmberVoiceActivityEvent) { lock.lock(); stored.append(event); lock.unlock() }
    var all: [AmberVoiceActivityEvent] { lock.lock(); defer { lock.unlock() }; return stored }
}

/// The duplex listener's pure parts (no microphone is touched): initial state, stop without start, and the
/// audio-thread tap state that turns buffers into voice events (barge-in rule included).
@MainActor
final class AmberDuplexListenerTests: XCTestCase {
    func testAFreshListenerIsIdle() {
        let listener = AmberDuplexListener()
        XCTAssertFalse(listener.hasFailed)
        XCTAssertFalse(listener.isListening)
        XCTAssertEqual(listener.currentText, "")
        listener.stop() // nothing started: a no-op
        listener.setCompanionSpeaking(true)
        listener.setCompanionSpeaking(false)
        var failed = false
        listener.onFailure = { failed = true }
        listener.interruptCapture() // not capturing: nothing to interrupt
        XCTAssertFalse(failed)
        XCTAssertFalse(listener.hasFailed)
    }

    private func buffer(amplitude: Float, seconds: Double = 0.1) -> AVAudioPCMBuffer {
        let rate = 44_100.0
        let frames = AVAudioFrameCount(rate * seconds)
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        buffer.frameLength = frames
        let samples = buffer.floatChannelData![0]
        for index in 0..<Int(frames) { samples[index] = index % 2 == 0 ? amplitude : -amplitude }
        return buffer
    }

    func testSpeechStartsAndEndsOnSilenceWithoutAnyRecording() {
        let events = TapEvents()
        let state = AmberDuplexTapState(config: .echoCancelled, onEvent: { events.add($0) })
        for _ in 0..<5 { state.process(buffer(amplitude: 0.0)) }
        XCTAssertEqual(events.all, [], "silence is not speech")
        for _ in 0..<4 { state.process(buffer(amplitude: 0.5)) }
        XCTAssertEqual(events.all, [.voiceStarted(duringCompanionSpeech: false)])
        for _ in 0..<12 { state.process(buffer(amplitude: 0.0)) }
        XCTAssertEqual(events.all, [.voiceStarted(duringCompanionSpeech: false), .voiceEnded],
                       "the utterance ends after the pause, reported by the listener, not by a Dart timer")
    }

    func testVoiceOverTheCompanionIsAReportedAsABargeIn() {
        let events = TapEvents()
        let state = AmberDuplexTapState(config: .echoCancelled, onEvent: { events.add($0) })
        state.setCompanionSpeaking(true)
        for _ in 0..<8 { state.process(buffer(amplitude: 0.5)) }
        XCTAssertEqual(events.all, [.voiceStarted(duringCompanionSpeech: true)])
    }

    func testCaptureHealthRestartsADeadOrSilentEngine() {
        typealias Health = AmberCaptureHealth
        XCTAssertEqual(Health.action(engineRunning: true, categoryIsPlayAndRecord: true, secondsSinceBuffer: 0.1), .none)
        XCTAssertEqual(Health.action(engineRunning: false, categoryIsPlayAndRecord: true, secondsSinceBuffer: 0.1), .restart,
                       "the engine stopped itself (configuration change)")
        XCTAssertEqual(Health.action(engineRunning: true, categoryIsPlayAndRecord: false, secondsSinceBuffer: 0.1), .restart,
                       "someone else changed the audio category (the coach's voice path)")
        XCTAssertEqual(Health.action(engineRunning: true, categoryIsPlayAndRecord: true, secondsSinceBuffer: 5), .restart,
                       "running but no audio arriving")
    }

    func testTheRecognizerGetsMonoAudioFromAMultiChannelInput() {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 2, interleaved: false)!
        let source = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 160)!
        source.frameLength = 160
        for channel in 0..<2 { for frame in 0..<160 { source.floatChannelData![channel][frame] = Float(channel + 1) / 10 } }
        let mono = AmberDuplexTapState.recognizerBuffer(source)
        XCTAssertEqual(mono.format.channelCount, 1)
        XCTAssertEqual(mono.frameLength, 160)
        XCTAssertEqual(mono.format.sampleRate, 16_000)
        XCTAssertEqual(mono.floatChannelData![0][0], 0.1, "the first (processed voice) channel")
        let alreadyMono = buffer(amplitude: 0.2)
        XCTAssertTrue(AmberDuplexTapState.recognizerBuffer(alreadyMono) === alreadyMono, "mono input is passed through")
    }

    func testSteadyNoiseKeepsVoiceActiveUntilTheTranscriptRuleEndsIt() {
        let events = TapEvents()
        let state = AmberDuplexTapState(config: .echoCancelled, onEvent: { events.add($0) })
        // A fan or television: steady, above the detector's threshold, never silent.
        for _ in 0..<60 { state.process(buffer(amplitude: 0.1)) }
        XCTAssertEqual(events.all, [.voiceStarted(duringCompanionSpeech: false)], "voice never ends by itself")
        XCTAssertTrue(state.snapshot().voiceActive)
        XCTAssertGreaterThan(state.snapshot().buffers, 0)

        state.forceVoiceEnd(learnNoise: true)
        XCTAssertFalse(state.snapshot().voiceActive)
        for _ in 0..<20 { state.process(buffer(amplitude: 0.1)) }
        XCTAssertEqual(events.all.count, 1, "the same noise is now the room's floor, not speech")
        for _ in 0..<4 { state.process(buffer(amplitude: 0.7)) }
        XCTAssertEqual(events.all.last, .voiceStarted(duringCompanionSpeech: false), "real speech is heard again")
    }

    func testForcedEndWithoutLearningKeepsThePreSpeechFloor() {
        let events = TapEvents()
        let state = AmberDuplexTapState(config: .echoCancelled, onEvent: { events.add($0) })
        for _ in 0..<4 { state.process(buffer(amplitude: 0.3)) }
        let floor = state.snapshot().noiseFloorDB
        state.forceVoiceEnd(learnNoise: false)
        XCTAssertFalse(state.snapshot().voiceActive)
        XCTAssertEqual(state.snapshot().noiseFloorDB, floor, "the person's own level is not learned as noise")
    }

    private func decide(
        voice: Bool = true, finishing: Bool = false, companion: Bool = false, text: Bool = true,
        sinceChange: Double = 4, voiceFor: Double = 4, level: Float = -30, floor: Float = -58, spread: Float = 20
    ) -> AmberEndOfTurn.Decision {
        AmberEndOfTurn.decide(
            voiceActive: voice, finishing: finishing, companionSpeaking: companion, hasText: text,
            secondsSinceTranscriptChange: sinceChange, secondsVoiceActive: voiceFor,
            levelDB: level, noiseFloorDB: floor, levelSpreadDB: spread)
    }

    func testStagnationNeverCutsOffSpeechThatIsStillMoving() {
        XCTAssertEqual(decide(), .none, "speech-like level and moving levels: the person is still talking")
        XCTAssertEqual(decide(level: -30, spread: 2), .endTurn, "flat audio and a frozen transcript: steady noise")
        XCTAssertEqual(decide(level: -55, spread: 20), .endTurn, "level back near the floor: the person stopped")
        XCTAssertEqual(decide(level: -55, sinceChange: 2.5), .none, "not yet 3 seconds")
        XCTAssertEqual(decide(companion: true, level: -55, spread: 2), .none, "the coach's echo is never a turn")
        XCTAssertEqual(decide(finishing: true, level: -55), .none)
        XCTAssertEqual(decide(voice: false, level: -55), .none)
    }

    func testVoiceWithoutWordsEndsAfterEightSeconds() {
        XCTAssertEqual(decide(text: false, voiceFor: 7), .none)
        XCTAssertEqual(decide(text: false, voiceFor: 9), .endNoise)
    }

    func testRecoveryPolicyCapsCoalescesAndResets() {
        var policy = AmberRecoveryPolicy()
        XCTAssertEqual(policy.request(now: 10), .restart)
        XCTAssertEqual(policy.request(now: 10.4), .coalesced, "the notification and the watchdog are one restart")
        XCTAssertEqual(policy.count, 1)
        policy.audioArrived(lastBufferUptime: 9)
        XCTAssertEqual(policy.count, 1, "a buffer from before the restart does not count")
        policy.audioArrived(lastBufferUptime: 10.2)
        XCTAssertEqual(policy.count, 0, "audio flows again: the counter is reset at once")
        var results: [AmberRecoveryPolicy.Decision] = []
        for index in 0..<7 { results.append(policy.request(now: 100 + Double(index) * 2)) }
        XCTAssertEqual(Array(results.prefix(6)), Array(repeating: .restart, count: 6))
        XCTAssertEqual(results.last, .giveUp, "more than six restarts without audio ends the conversation")
    }

    func testTheRequestIsClearedWithoutBuffersBeingKept() {
        let events = TapEvents()
        let state = AmberDuplexTapState(config: .unprocessed, onEvent: { events.add($0) })
        state.setRequest(nil) // no recognizer attached: buffers are only measured, then dropped
        state.process(buffer(amplitude: 0.5))
        XCTAssertEqual(events.all, [], "a single short buffer is below the minimum voice duration")
    }
}
