# Native visual restoration

Reuse check: restore DateWise's existing Evening theme, bundled Newsreader/Inter fonts, approved portraits and portrait-stage widget; no new design system, voice engine or service.

## Reference and scope

The last revision before the audio-only presentation change is `b95eb31316797897ed4fb74f61210d94b4d32318`. Commit `0715fbae5b` removed the voice-mode portrait stage. The current branch retains the same theme, all bundled fonts, coach portraits, five-tab shell, Welcome, Onboarding, Home, Coaches, Progress, Paywall, Photo Coach and legal/help screens as that reference. Settings keeps the later Supertonic-only changes; retired backup-voice settings must not return.

Restore the coach portrait in the conversation header and beside coach messages. Restore the earlier portrait window, evening card, gold speaking border and show/hide control on tall phones. Small phones, large accessibility text and an open keyboard keep the compact layout so the current microphone and Stop controls remain reachable.

Do not restore the old elapsed timer, read-aloud switch, legacy captions or microphone behavior. Those would change the owner's current approved conversation experience or reintroduce retired controls. The current conversation remains the single visible copy of each reply.

## Preservation checks

- The entire `_ChatScreenState` block before its UI methods is byte-identical to the branch's `c40e39e` source.
- The current `_VoiceDock` and all following controls are byte-identical.
- No voice, speech, AI, subscription, storage, key protection, backup, backend or workflow file is changed.
- Website code and voices are untouched.
- Local rendering uses simulated devices and stand-in speech/store services, not a real iPhone and not live speech-quality testing.

## Release boundary

Keep the existing TestFlight approval gate. No CI dispatch, new TestFlight build, merge, White Glove, public deployment or commercial release is authorized by this restoration.
