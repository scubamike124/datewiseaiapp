// Copied unchanged from AI LIVE: scubamike124/amber-chat-ios, branch claude/kolvana-voice-bargein @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// App/Avatar/AmberTurnTaking.swift. Reused by DateWise for hands-free coach conversation (see AmberHandsFreeConversation.swift).

import Foundation

/// The turn-taking rules of a hands-free conversation (acceptance gates 3 and 4). A pure state machine: events
/// go in, effects come out, and nothing here touches audio, networking or a clock, so every rule is unit tested
/// without a device. The coordinator (AmberHandsFreeConversation) performs the effects.
///
/// Rules:
/// - While listening, the person simply talks; there is no button.
/// - If the person's voice is detected while a reply is being fetched or spoken (a barge-in), the reply is
///   cancelled at once (`cancelReply`) and the machine listens to what they say. Replies that were already in
///   flight are made stale by bumping the turn number, so late chunks or callbacks from them are ignored.
/// - A finished utterance with text becomes the next turn (`submit`), flagged `interruptedReply` when it cut the
///   previous reply short so the answer can respond to the interruption and keep context.
/// - An utterance with no text (a cough, noise, the companion's own echo) returns to listening and drops nothing
///   else; if it had cut a reply, that fact is remembered for the next real utterance.
/// - Mute and end stop capture and speech immediately.
struct AmberTurnMachine: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Not in a hands-free conversation.
        case off
        /// Waiting for the person to speak.
        case listening
        /// The person is speaking.
        case userSpeaking
        /// The utterance was sent; waiting for the first spoken chunk of the reply.
        case thinking
        /// The companion is speaking.
        case speaking
        /// Microphone muted by the person.
        case muted
    }

    enum Event: Equatable, Sendable {
        case begin
        case end
        case setMuted(Bool)
        /// Voice detected by the voice activity detector.
        case userVoiceDetected
        /// The utterance ended; `text` is the final transcript (may be empty).
        case userUtterance(String)
        /// The first chunk of the reply for this turn began to be spoken.
        case replyStarted(turn: Int)
        /// The whole reply for this turn was spoken.
        case replyFinished(turn: Int)
        /// The reply for this turn failed or produced nothing to say.
        case replyFailed(turn: Int)
    }

    enum Effect: Equatable, Sendable {
        case startListening
        case stopListening
        /// Stop the reply stream and the companion's speech now. Safe to repeat.
        case cancelReply
        case submit(text: String, turn: Int, interruptedReply: Bool)
    }

    private(set) var phase: Phase = .off
    /// Increases on every user turn and every cancellation; events carrying an older number are ignored.
    private(set) var turn = 0
    /// A reply was cut off and the next submitted utterance should say so.
    private var interruptedReply = false

    init() {}

    var isActive: Bool { phase != .off }
    /// The companion is speaking or about to, so the microphone must apply the stricter barge-in rule.
    var companionIsSpeaking: Bool { phase == .speaking || phase == .thinking }

    @discardableResult
    mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case .begin:
            guard phase == .off || phase == .muted else { return [] }
            phase = .listening
            interruptedReply = false
            return [.startListening]

        case .end:
            guard phase != .off else { return [] }
            phase = .off
            turn += 1
            interruptedReply = false
            return [.cancelReply, .stopListening]

        case let .setMuted(muted):
            if muted {
                guard phase != .off, phase != .muted else { return [] }
                phase = .muted
                turn += 1
                interruptedReply = false
                return [.cancelReply, .stopListening]
            }
            guard phase == .muted else { return [] }
            phase = .listening
            return [.startListening]

        case .userVoiceDetected:
            switch phase {
            case .listening:
                phase = .userSpeaking
                return []
            case .speaking, .thinking:
                // Barge-in: stop at once and listen.
                phase = .userSpeaking
                turn += 1
                interruptedReply = true
                return [.cancelReply]
            case .off, .userSpeaking, .muted:
                return []
            }

        case let .userUtterance(text):
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            var effects: [Effect] = []
            switch phase {
            case .listening, .userSpeaking:
                break
            case .speaking, .thinking:
                // The utterance ended without a separate voice event (the detector missed the start): treat it
                // as a barge-in rather than talking over the person.
                guard !trimmed.isEmpty else { return [] }
                interruptedReply = true
                effects.append(.cancelReply)
            case .off, .muted:
                return []
            }
            guard !trimmed.isEmpty else {
                phase = .listening
                return effects
            }
            turn += 1
            phase = .thinking
            effects.append(.submit(text: trimmed, turn: turn, interruptedReply: interruptedReply))
            interruptedReply = false
            return effects

        case let .replyStarted(eventTurn):
            guard eventTurn == turn, phase == .thinking else { return [] }
            phase = .speaking
            return []

        case let .replyFinished(eventTurn), let .replyFailed(eventTurn):
            guard eventTurn == turn, phase == .thinking || phase == .speaking else { return [] }
            phase = .listening
            return []
        }
    }
}
