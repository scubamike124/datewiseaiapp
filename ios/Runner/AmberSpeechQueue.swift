// Copied unchanged from AI LIVE: scubamike124/amber-chat-ios, branch claude/kolvana-voice-bargein @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// App/Avatar/AmberSpeechQueue.swift. Reused by DateWise for hands-free coach conversation (see AmberHandsFreeConversation.swift).

import Foundation

/// What the person actually heard of a reply that was cut off by an interruption, and what they did not.
/// Lets the conversation keep context: the next turn can say "you were interrupted after ...".
struct AmberInterruptedReply: Equatable, Sendable {
    /// Chunks that finished playing.
    let spoken: [String]
    /// The chunk that was playing when speech was cancelled, if any (heard in part).
    let partial: String?
    /// Chunks that were queued but never started.
    let unspoken: [String]

    var wasCut: Bool { partial != nil || !unspoken.isEmpty }

    /// Plain text of what was heard (the partial chunk is included, marked with an ellipsis).
    var heardText: String {
        let finished = spoken.joined(separator: " ")
        guard let partial else { return finished }
        return finished.isEmpty ? partial + "…" : finished + " " + partial + "…"
    }

    var notHeardText: String { unspoken.joined(separator: " ") }

    static let maximumHeardCharacters = 600
    static let maximumNotHeardCharacters = 300

    /// A short note for the language model so the answer to an interruption stays in context. It is context for
    /// the assistant only and is never shown to the person as their words.
    func contextNote(isSpanish: Bool) -> String? {
        guard wasCut else { return nil }
        let heard = String(heardText.suffix(Self.maximumHeardCharacters))
        let rest = String(notHeardText.prefix(Self.maximumNotHeardCharacters))
        if isSpanish {
            var note = "La persona te interrumpió mientras hablabas."
            if !heard.isEmpty { note += " Alcanzó a oír: «\(heard)»." }
            if !rest.isEmpty { note += " Aún no habías dicho: «\(rest)»." }
            return note
        }
        var note = "The person interrupted you while you were speaking."
        if !heard.isEmpty { note += " They heard: \"\(heard)\"." }
        if !rest.isEmpty { note += " You had not yet said: \"\(rest)\"." }
        return note
    }
}

/// Mirrors the chunks handed to the speech synthesizer so that, on cancellation, it is known exactly which were
/// heard, which were playing and which never started. Pure bookkeeping: the synthesizer owns the real queue.
struct AmberSpeechQueue: Equatable, Sendable {
    struct Item: Equatable, Sendable {
        let id: Int
        let text: String
    }

    private(set) var pending: [Item] = []
    private(set) var current: Item?
    private(set) var finished: [Item] = []
    private var nextID = 0

    /// Chunks queued or playing; zero when everything has been heard or cancelled.
    var outstanding: Int { pending.count + (current == nil ? 0 : 1) }
    var isIdle: Bool { outstanding == 0 }

    /// Registers a chunk and returns its tag (use it to report start and finish).
    @discardableResult
    mutating func enqueue(_ text: String) -> Int {
        let item = Item(id: nextID, text: text)
        nextID += 1
        pending.append(item)
        return item.id
    }

    /// The synthesizer began this chunk. Anything queued ahead of it that was never reported is treated as played.
    mutating func didStart(_ id: Int) {
        guard let position = pending.firstIndex(where: { $0.id == id }) else { return }
        if let running = current { finished.append(running) }
        finished.append(contentsOf: pending[..<position])
        current = pending[position]
        pending.removeSubrange(...position)
    }

    /// The synthesizer finished this chunk (it may not have been reported as started).
    mutating func didFinish(_ id: Int) {
        if current?.id == id {
            if let running = current { finished.append(running) }
            current = nil
        } else if let position = pending.firstIndex(where: { $0.id == id }) {
            finished.append(contentsOf: pending[...position])
            pending.removeSubrange(...position)
        }
    }

    /// Cancels everything outstanding and reports what was and was not heard. The queue is empty afterwards and
    /// keeps its tags increasing, so a late callback for a cancelled chunk cannot be mistaken for a new one.
    mutating func cancel() -> AmberInterruptedReply {
        let report = AmberInterruptedReply(
            spoken: finished.map(\.text), partial: current?.text, unspoken: pending.map(\.text)
        )
        pending = []
        current = nil
        finished = []
        return report
    }

    /// Starts a new reply. Tags keep increasing across replies.
    mutating func beginReply() {
        pending = []
        current = nil
        finished = []
    }
}
