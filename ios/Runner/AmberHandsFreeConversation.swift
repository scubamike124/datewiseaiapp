// Adapted from AI LIVE: scubamike124/amber-chat-ios, branch claude/kolvana-voice-bargein @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// App/Avatar/AmberHandsFreeConversation.swift. The coordination is the same: one AmberTurnMachine drives the
// listener (apply events, run effects, tell the listener whether the companion is speaking). Left out, because
// DateWise has no Amber persona/avatar speech object: AmberAvatarSpeech/AmberStreamingVoice, the sentence
// chunker and the SpeechQueue wiring. The coach's voice is spoken by Dart (flutter_tts) and the reply is fetched
// by Dart, so the machine's reply events come in from Dart (replyStarted / replyFinished / replyFailed) and its
// effects go out as plain callbacks that the Flutter channel forwards.

import Foundation

@MainActor
final class AmberHandsFreeConversation {
    /// The person's voice started. `interruptedReply` is true when it cut the coach's reply short (barge-in).
    var onTurnStart: ((_ interruptedReply: Bool) -> Void)?
    /// A finished utterance with text: the next turn. `interruptedReply` is true when it cut the previous reply short.
    var onFinal: ((_ text: String, _ turn: Int, _ interruptedReply: Bool) -> Void)?
    var onPartial: ((String) -> Void)?
    var onEchoCancellation: ((Bool) -> Void)?
    var onFailure: (() -> Void)?

    private var machine = AmberTurnMachine()
    private let listener: any AmberHandsFreeListening

    init(listener: any AmberHandsFreeListening) {
        self.listener = listener
        listener.onVoiceEvent = { [weak self] event in
            guard case .voiceStarted = event else { return }
            self?.apply(.userVoiceDetected)
        }
        listener.onUtterance = { [weak self] text in
            self?.apply(.userUtterance(text))
        }
        listener.onPartial = { [weak self] text in self?.onPartial?(text) }
        listener.onEchoCancellationChange = { [weak self] active in self?.onEchoCancellation?(active) }
        listener.onFailure = { [weak self] in
            guard let self else { return }
            self.apply(.end)
            self.onFailure?()
        }
    }

    var isActive: Bool { machine.isActive }
    /// The turn machine's phase and turn number, for the on-device diagnostic log.
    var statusText: String { "phase=\(machine.phase) turn=\(machine.turn)" }
    var currentText: String { listener.currentText }

    /// Starts listening. There is no push-to-talk: the person just talks. False when capture could not start.
    func begin(localeIdentifier: String) async -> Bool {
        guard machine.phase == .off else { return false }
        apply(.begin)
        await listener.start(localeIdentifier: localeIdentifier)
        if listener.hasFailed {
            apply(.end)
            return false
        }
        return machine.isActive
    }

    func end() { apply(.end) }

    func replyStarted(turn: Int) { apply(.replyStarted(turn: turn)) }
    func replyFinished(turn: Int) { apply(.replyFinished(turn: turn)) }
    func replyFailed(turn: Int) { apply(.replyFailed(turn: turn)) }

    // MARK: Machine

    private func apply(_ event: AmberTurnMachine.Event) {
        let before = machine.phase
        let effects = machine.handle(event)
        var cancelled = false
        for effect in effects {
            switch effect {
            case .startListening:
                break // begin() starts the listener itself so that it can report whether it started
            case .stopListening:
                listener.stop()
            case .cancelReply:
                cancelled = true
            case let .submit(text, turn, interrupted):
                onFinal?(text, turn, interrupted)
            }
        }
        if event == .userVoiceDetected {
            if cancelled {
                onTurnStart?(true)
            } else if before == .listening {
                onTurnStart?(false)
            }
        }
        listener.setCompanionSpeaking(machine.companionIsSpeaking)
    }
}

@MainActor
protocol AmberHandsFreeListening: AnyObject {
    var onVoiceEvent: ((AmberVoiceActivityEvent) -> Void)? { get set }
    var onUtterance: ((String) -> Void)? { get set }
    var onPartial: ((String) -> Void)? { get set }
    var onEchoCancellationChange: ((Bool) -> Void)? { get set }
    var onFailure: (() -> Void)? { get set }
    var currentText: String { get }
    var hasFailed: Bool { get }
    func start(localeIdentifier: String) async
    func stop()
    func setCompanionSpeaking(_ speaking: Bool)
}

extension AmberDuplexListener: AmberHandsFreeListening {
    var hasFailed: Bool { failure != nil }
}
