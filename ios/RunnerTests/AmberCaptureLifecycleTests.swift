// DateWise addition. Pure logic (no audio, no UIKit): the microphone's lifetime rules in AmberCaptureLifecycle.swift.
// Runs on Linux (SwiftPM package that symlinks the source) and in the Mac CI job (RunnerTests).
import XCTest
@testable import Runner

final class AmberCaptureLifecycleTests: XCTestCase {
    private func started(_ life: inout AmberCaptureLifecycle) -> Int {
        guard case let .begin(generation) = life.requestStart(appActive: true) else {
            XCTFail("expected a start")
            return -1
        }
        return generation
    }

    func testStartThenSucceedListens() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.phase, .starting)
        XCTAssertEqual(life.checkpoint(generation: g), .proceed)
        XCTAssertEqual(life.startSucceeded(generation: g), .proceed)
        XCTAssertEqual(life.phase, .listening)
        XCTAssertTrue(life.isLive)
    }

    func testCancelDuringStartKillsTheStart() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.stop(.requested), .tearDown)
        XCTAssertEqual(life.phase, .idle)
        XCTAssertEqual(life.checkpoint(generation: g), .cancelledTearDown, "what the start created must be torn down")
        XCTAssertEqual(life.startSucceeded(generation: g), .cancelledTearDown)
        XCTAssertEqual(life.phase, .idle, "a late success must not make it listening")
    }

    func testBackgroundDuringStartKillsTheStartAndBlocksNewOnes() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.stop(.background), .tearDown)
        XCTAssertEqual(life.startSucceeded(generation: g), .cancelledTearDown)
        XCTAssertEqual(life.phase, .idle)
        XCTAssertEqual(life.requestStart(appActive: true), .refusedInactive, "still suspended until the app is active again")
        life.appBecameActive()
        if case .begin = life.requestStart(appActive: true) {} else { XCTFail("one tap resumes") }
    }

    func testLockDuringStart() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.stop(.screenLock), .tearDown)
        XCTAssertEqual(life.startSucceeded(generation: g), .cancelledTearDown)
        XCTAssertEqual(life.requestStart(appActive: true), .refusedInactive)
    }

    func testResignActiveDuringStart() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.stop(.resignActive), .tearDown)
        XCTAssertNotEqual(life.checkpoint(generation: g), .proceed)
        XCTAssertEqual(life.requestStart(appActive: true), .refusedInactive)
    }

    func testInterruptionAndRouteLossDuringStartCancelButDoNotSuspend() {
        for reason in [AmberCaptureLifecycle.StopReason.interruption, .routeLoss, .failure] {
            var life = AmberCaptureLifecycle()
            let g = started(&life)
            XCTAssertEqual(life.stop(reason), .tearDown)
            XCTAssertEqual(life.checkpoint(generation: g), .cancelledTearDown, "\(reason)")
            XCTAssertFalse(life.suspended, "\(reason)")
            if case .begin = life.requestStart(appActive: true) {} else { XCTFail("\(reason): may start again") }
        }
    }

    func testStartWhileSuspendedOrInactiveIsRefused() {
        var life = AmberCaptureLifecycle()
        XCTAssertEqual(life.requestStart(appActive: false), .refusedInactive, "queued start that runs in the background")
        XCTAssertEqual(life.phase, .idle)
        XCTAssertEqual(life.stop(.background), .nothingToStop)
        XCTAssertEqual(life.requestStart(appActive: true), .refusedInactive, "the latch holds even if the OS says active")
    }

    func testStartAfterCancelIsAFreshSession() {
        var life = AmberCaptureLifecycle()
        let first = started(&life)
        life.stop(.requested)
        let second = started(&life)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(life.checkpoint(generation: second), .proceed)
    }

    func testDoubleStartDoesNotDisturbTheRunningOne() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertEqual(life.requestStart(appActive: true), .alreadyRunning)
        XCTAssertEqual(life.checkpoint(generation: g), .proceed)
        XCTAssertEqual(life.startSucceeded(generation: g), .proceed)
        XCTAssertEqual(life.requestStart(appActive: true), .alreadyRunning, "also while listening")
        XCTAssertEqual(life.phase, .listening)
    }

    func testStopWithoutStartIsHarmless() {
        var life = AmberCaptureLifecycle()
        XCTAssertEqual(life.stop(.requested), .nothingToStop)
        XCTAssertEqual(life.stop(.requested), .nothingToStop)
        XCTAssertEqual(life.phase, .idle)
        XCTAssertFalse(life.suspended)
        if case .begin = life.requestStart(appActive: true) {} else { XCTFail("start still works") }
    }

    func testRapidStartCancelStartDoesNotLetTheOldStartTouchTheNewOne() {
        var life = AmberCaptureLifecycle()
        let first = started(&life)
        life.stop(.requested)
        let second = started(&life)
        XCTAssertEqual(life.checkpoint(generation: first), .cancelledSuperseded, "old start touches nothing shared")
        XCTAssertEqual(life.startSucceeded(generation: first), .cancelledSuperseded)
        XCTAssertEqual(life.phase, .starting, "the new start is unaffected")
        XCTAssertEqual(life.startSucceeded(generation: second), .proceed)
        XCTAssertEqual(life.phase, .listening)
    }

    func testRapidCancelStormEndsIdle() {
        var life = AmberCaptureLifecycle()
        var tokens: [Int] = []
        for _ in 0..<50 {
            tokens.append(started(&life))
            life.stop(.requested)
        }
        XCTAssertEqual(life.phase, .idle)
        XCTAssertEqual(Set(tokens).count, 50, "every start has its own token")
        for token in tokens { XCTAssertEqual(life.checkpoint(generation: token), .cancelledTearDown) }
    }

    func testStopWhileListeningTearsDownAndInvalidatesEverything() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        life.startSucceeded(generation: g)
        XCTAssertEqual(life.stop(.screenLock), .tearDown)
        XCTAssertEqual(life.phase, .idle)
        XCTAssertEqual(life.checkpoint(generation: g), .cancelledTearDown)
    }

    func testStartFailedOnlyReportsWhenStillCurrent() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        XCTAssertTrue(life.startFailed(generation: g))
        XCTAssertEqual(life.phase, .idle)
        let h = started(&life)
        life.stop(.requested)
        XCTAssertFalse(life.startFailed(generation: h), "a stop got there first: that is a cancel, not a failure")
    }

    func testBackgroundThenForegroundThenStart() {
        var life = AmberCaptureLifecycle()
        let g = started(&life)
        life.startSucceeded(generation: g)
        life.stop(.background)
        XCTAssertEqual(life.requestStart(appActive: true), .refusedInactive)
        life.appBecameActive()
        let h = started(&life)
        XCTAssertGreaterThan(h, g)
    }
}
