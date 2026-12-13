// Ported unchanged (apart from the module import) from AI LIVE: scubamike124/amber-chat-ios @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// Tests/AmberTurnTakingTests.swift, AmberVoiceActivityTests.swift, AmberSpeechQueueTests.swift. Pure logic, no audio.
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

