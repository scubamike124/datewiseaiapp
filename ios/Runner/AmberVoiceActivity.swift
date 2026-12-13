// Copied from AI LIVE: scubamike124/amber-chat-ios, branch claude/kolvana-voice-bargein @ b336472c34eeb1e2d9d8402cee561a3747180a27,
// App/Avatar/AmberVoiceActivity.swift. Reused by DateWise for hands-free coach conversation (see AmberHandsFreeConversation.swift).
// DateWise addition: forceEnd(noiseDB:) (steady noise above the threshold kept voice active for ever).

import Foundation

/// Tunable thresholds for deciding when the person is talking.
struct AmberVoiceActivityConfig: Equatable, Sendable {
    /// How far above the measured room noise, in dB, a frame must be to count as voice.
    var speechMarginDB: Float = 12
    /// Never treat anything quieter than this (dBFS) as voice, however quiet the room.
    var absoluteFloorDB: Float = -50
    /// Voice must last this long (seconds) before it counts as speech, so a click or a cough does not.
    var minimumVoiceSeconds: Double = 0.12
    /// Silence this long (seconds) after speech ends the utterance.
    var endSilenceSeconds: Double = 0.9
    /// Noise floor follows the room: it rises slowly (dB per second) and falls quickly.
    var floorRiseDBPerSecond: Float = 1.5
    var floorFallDBPerSecond: Float = 20
    var initialNoiseFloorDB: Float = -58
    /// While the companion is speaking, extra margin (dB) and extra duration (seconds) are required, because
    /// some of its own voice may leak into the microphone.
    var companionMarginBoostDB: Float = 0
    var companionExtraVoiceSeconds: Double = 0
    /// After the companion starts speaking, ignore the microphone this long (seconds) while echo cancellation
    /// settles.
    var companionGraceSeconds: Double = 0.25

    /// Voice processing (echo cancellation) is active: the speaker's own voice is mostly removed.
    static let echoCancelled = AmberVoiceActivityConfig(companionMarginBoostDB: 3, companionExtraVoiceSeconds: 0.06)

    /// No echo cancellation (for example a route where voice processing could not be enabled): demand a much
    /// louder, longer voice before interrupting.
    static let unprocessed = AmberVoiceActivityConfig(
        companionMarginBoostDB: 12, companionExtraVoiceSeconds: 0.18, companionGraceSeconds: 0.4
    )
}

enum AmberVoiceActivityEvent: Equatable, Sendable {
    /// Speech began. `duringCompanionSpeech` is true for a barge-in.
    case voiceStarted(duringCompanionSpeech: Bool)
    /// Speech ended after the configured silence.
    case voiceEnded
}

/// Energy-based voice activity detection with an adaptive noise floor and a barge-in rule. Pure: it takes one
/// level reading at a time and returns at most one event, so it is deterministic and unit tested. Safe to run on
/// the realtime audio thread (no allocation).
struct AmberVoiceActivityDetector: Sendable {
    private(set) var config: AmberVoiceActivityConfig
    private(set) var noiseFloorDB: Float
    private(set) var isVoiceActive = false
    private var voiceSeconds: Double = 0
    private var silenceSeconds: Double = 0
    private var companionSeconds: Double = 0
    private var wasCompanionSpeaking = false

    init(config: AmberVoiceActivityConfig = .echoCancelled) {
        self.config = config
        noiseFloorDB = config.initialNoiseFloorDB
    }

    mutating func reset() {
        noiseFloorDB = config.initialNoiseFloorDB
        isVoiceActive = false
        voiceSeconds = 0
        silenceSeconds = 0
        companionSeconds = 0
        wasCompanionSpeaking = false
    }

    /// Ends a voice run the energy rule never ended. With `noiseDB` the level is learned as the room's noise (steady
    /// noise); without it the pre-speech floor is kept and only the voice state is reset.
    mutating func forceEnd(noiseDB: Float?) {
        isVoiceActive = false
        voiceSeconds = 0
        silenceSeconds = 0
        if let noiseDB, noiseDB.isFinite { noiseFloorDB = min(-30, max(-80, noiseDB)) }
    }

    mutating func updateConfig(_ newConfig: AmberVoiceActivityConfig) {
        config = newConfig
    }

    /// dBFS of a linear amplitude (0...1), floored at -120 for silence and non-finite input.
    static func decibels(amplitude: Float) -> Float {
        guard amplitude.isFinite, amplitude > 1e-6 else { return -120 }
        return 20 * log10(amplitude)
    }

    /// Feeds one reading: `decibels` is the frame level, `duration` its length in seconds.
    mutating func process(decibels rawDecibels: Float, duration: Double, companionSpeaking: Bool) -> AmberVoiceActivityEvent? {
        guard duration > 0, duration.isFinite else { return nil }
        let level = rawDecibels.isFinite ? rawDecibels : -120

        if companionSpeaking {
            companionSeconds = wasCompanionSpeaking ? companionSeconds + duration : duration
        } else {
            companionSeconds = 0
        }
        wasCompanionSpeaking = companionSpeaking
        let inGrace = companionSpeaking && companionSeconds <= config.companionGraceSeconds && !isVoiceActive

        let margin = config.speechMarginDB + (companionSpeaking ? config.companionMarginBoostDB : 0)
        let threshold = max(config.absoluteFloorDB, noiseFloorDB + margin)
        let isVoice = !inGrace && level >= threshold

        if isVoiceActive {
            if isVoice {
                silenceSeconds = 0
            } else {
                silenceSeconds += duration
                if silenceSeconds >= config.endSilenceSeconds {
                    isVoiceActive = false
                    voiceSeconds = 0
                    silenceSeconds = 0
                    return .voiceEnded
                }
            }
            return nil
        }

        if isVoice {
            voiceSeconds += duration
            let needed = config.minimumVoiceSeconds + (companionSpeaking ? config.companionExtraVoiceSeconds : 0)
            if voiceSeconds >= needed {
                isVoiceActive = true
                silenceSeconds = 0
                return .voiceStarted(duringCompanionSpeech: companionSpeaking)
            }
        } else {
            // A brief dip does not erase a voice run, but sustained quiet does.
            voiceSeconds = max(0, voiceSeconds - duration)
        }

        // Learn the room's noise only from frames that are not voice and while the companion is silent, so its
        // own leaked voice does not raise the floor.
        if !isVoice, voiceSeconds == 0, !companionSpeaking {
            if level < noiseFloorDB {
                noiseFloorDB = max(level, noiseFloorDB - config.floorFallDBPerSecond * Float(duration))
            } else {
                noiseFloorDB = min(level, noiseFloorDB + config.floorRiseDBPerSecond * Float(duration))
            }
            noiseFloorDB = min(-30, max(-80, noiseFloorDB))
        }
        return nil
    }
}
