// DateWise addition (not from AI LIVE). Pure decision logic for the microphone's lifetime: no AVFoundation, no UIKit, no
// clock, so it is unit tested on Linux and on the Mac CI job.
//
// Problem it solves (privacy): a stop of any kind (Dart `cancel`, the app leaving the foreground, the screen locking, an
// audio interruption, a lost route) must win over a start that is still in progress. Without a token, work that was
// started before the stop (permission check, audio session activation, engine start) could finish after it and leave the
// microphone running in the background. Every start therefore gets a generation number; every stop bumps the
// generation; every continuation of a start asks `checkpoint` and, if it is no longer current, cleans up and reports
// "cancelled" instead of going on.
//
// States: idle -> starting -> listening -> idle (stopping is instantaneous: teardown is synchronous on the main actor).

struct AmberCaptureLifecycle: Equatable, Sendable {
    enum Phase: Equatable, Sendable { case idle, starting, listening }

    /// Why capture was stopped. The first three also latch `suspended`: no new start is accepted until the app is
    /// active again (the person then taps once to resume).
    enum StopReason: Equatable, Sendable {
        case requested      // Dart stop / cancel
        case background     // didEnterBackground
        case resignActive   // willResignActive
        case screenLock     // protectedDataWillBecomeUnavailable
        case interruption   // AVAudioSession interruption began (call, Siri, alarm)
        case routeLoss      // old device unavailable
        case failure        // capture could not be kept alive

        var suspendsUntilActive: Bool {
            switch self {
            case .background, .resignActive, .screenLock: return true
            case .requested, .interruption, .routeLoss, .failure: return false
            }
        }
    }

    enum StartDecision: Equatable, Sendable {
        /// Go ahead; carry this generation through every step.
        case begin(generation: Int)
        /// A start or a session is already there: do nothing (the running one is not disturbed).
        case alreadyRunning
        /// The app is not active, or was just backgrounded / locked: refuse, report "cancelled".
        case refusedInactive
    }

    /// What a continuation of a start must do after any asynchronous step.
    enum Checkpoint: Equatable, Sendable {
        case proceed
        /// A stop happened and nothing newer is running: tear down whatever this start created, report "cancelled".
        case cancelledTearDown
        /// A stop happened and a newer start owns the shared engine: touch nothing, report "cancelled".
        case cancelledSuperseded
    }

    enum StopDecision: Equatable, Sendable {
        /// A start or session was live: tear everything down.
        case tearDown
        /// Nothing was live (the generation was still bumped so an in-flight token is dead).
        case nothingToStop
    }

    private(set) var phase: Phase = .idle
    private(set) var generation = 0
    /// Latched by background / resign active / screen lock; cleared by `appBecameActive`.
    private(set) var suspended = false

    /// `appActive` is what the operating system says right now (applicationState == .active and protected data
    /// available): checked at the moment of the start, so a start queued before a background notification is refused.
    mutating func requestStart(appActive: Bool) -> StartDecision {
        guard appActive, !suspended else { return .refusedInactive }
        guard phase == .idle else { return .alreadyRunning }
        generation += 1
        phase = .starting
        return .begin(generation: generation)
    }

    /// Ask after every await / blocking step of a start.
    func checkpoint(generation token: Int) -> Checkpoint {
        if token == generation, phase != .idle { return .proceed }
        return phase == .idle ? .cancelledTearDown : .cancelledSuperseded
    }

    /// The start finished its last step. `.proceed` means listening is now real; anything else means cancelled.
    @discardableResult
    mutating func startSucceeded(generation token: Int) -> Checkpoint {
        let result = checkpoint(generation: token)
        if result == .proceed { phase = .listening }
        return result
    }

    /// The start threw. True when it was still the current one (report the failure); false when a stop got there first.
    @discardableResult
    mutating func startFailed(generation token: Int) -> Bool {
        guard token == generation, phase == .starting else { return false }
        phase = .idle
        return true
    }

    /// Any stop. Always invalidates every outstanding token.
    @discardableResult
    mutating func stop(_ reason: StopReason) -> StopDecision {
        generation += 1
        if reason.suspendsUntilActive { suspended = true }
        let wasLive = phase != .idle
        phase = .idle
        return wasLive ? .tearDown : .nothingToStop
    }

    /// The app is active again and protected data is available. Does not start anything.
    mutating func appBecameActive() { suspended = false }

    var isLive: Bool { phase != .idle }
}
