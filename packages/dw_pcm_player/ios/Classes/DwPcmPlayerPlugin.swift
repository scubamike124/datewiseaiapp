import AVFoundation
import Flutter
import Network
import UIKit

/// Plays one sentence of neural-voice speech (a 16-bit mono WAV from Dart) with AVAudioPlayer.
///
/// This is deliberately NOT an audio engine and does not own the audio session:
///  - keepSession == true (hands-free: the duplex listener's voice-processing I/O owns the .playAndRecord session):
///    the session is not touched at all, so echo cancellation and the microphone keep running;
///  - keepSession == false: the same ducking playback session the Apple voice uses is set, and released a moment
///    after the last sentence (so other apps' audio is restored, but not between two sentences of one reply).
/// Barge-in calls stop, which silences the player immediately.
public final class DwPcmPlayerPlugin: NSObject, FlutterPlugin, AVAudioPlayerDelegate {
  private let channel: FlutterMethodChannel
  private var player: AVAudioPlayer?
  private var playId: Int?
  private var ownsSession = false
  private var releaseTimer: Timer?

  init(channel: FlutterMethodChannel) {
    self.channel = channel
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "datewise/pcm_player", binaryMessenger: registrar.messenger())
    let instance = DwPcmPlayerPlugin(channel: channel)
    registrar.addMethodCallDelegate(instance, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "play":
      guard let args = call.arguments as? [String: Any],
            let id = args["id"] as? Int,
            let wav = args["wav"] as? FlutterStandardTypedData else {
        result(FlutterError(code: "args", message: "id and wav are required", details: nil))
        return
      }
      play(id: id, wav: wav.data, keepSession: args["keepSession"] as? Bool ?? false, result: result)
    case "stop":
      stopNow()
      result(nil)
    case "yieldSession":
      // The Apple voice (or the microphone) is about to use the session: never release it under them.
      releaseTimer?.invalidate()
      releaseTimer = nil
      ownsSession = false
      result(nil)
    case "networkIsExpensive":
      // True on cellular or a personal hotspot: the consent card then warns before a 67 MB download.
      let monitor = NWPathMonitor()
      var answered = false
      monitor.pathUpdateHandler = { path in
        DispatchQueue.main.async {
          guard !answered else { return }
          answered = true
          monitor.cancel()
          result(path.isExpensive || path.usesInterfaceType(.cellular))
        }
      }
      monitor.start(queue: DispatchQueue.global(qos: .utility))
    case "excludeFromBackup":
      if let args = call.arguments as? [String: Any], let path = args["path"] as? String {
        var url = URL(fileURLWithPath: path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
      }
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func play(id: Int, wav: Data, keepSession: Bool, result: @escaping FlutterResult) {
    stopNow()
    releaseTimer?.invalidate()
    releaseTimer = nil
    if keepSession {
      // Hands-free owns the session now: this plugin must not release it later.
      ownsSession = false
    } else {
      do {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio,
                                options: [.mixWithOthers, .duckOthers, .allowBluetoothA2DP])
        try session.setActive(true)
        ownsSession = true
      } catch {
        result(FlutterError(code: "session", message: error.localizedDescription, details: nil))
        return
      }
    }
    do {
      let p = try AVAudioPlayer(data: wav)
      p.delegate = self
      p.prepareToPlay()
      guard p.play() else {
        result(FlutterError(code: "play", message: "AVAudioPlayer refused to start", details: nil))
        return
      }
      player = p
      playId = id
      let session = AVAudioSession.sharedInstance()
      result(session.outputLatency + session.ioBufferDuration)
    } catch {
      result(FlutterError(code: "play", message: error.localizedDescription, details: nil))
    }
  }

  private func stopNow() {
    guard let p = player else { return }
    player = nil
    let id = playId
    playId = nil
    p.delegate = nil
    p.stop()
    if let id = id { channel.invokeMethod("ended", arguments: ["id": id, "completed": false]) }
    scheduleRelease()
  }

  public func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
    guard p === player, let id = playId else { return }
    player = nil
    playId = nil
    channel.invokeMethod("ended", arguments: ["id": id, "completed": flag])
    scheduleRelease()
  }

  public func audioPlayerDecodeErrorDidOccur(_ p: AVAudioPlayer, error: Error?) {
    audioPlayerDidFinishPlaying(p, successfully: false)
  }

  /// Gives other apps' audio back shortly after the coach stops talking; not between two sentences of one reply.
  private func scheduleRelease() {
    guard ownsSession else { return }
    releaseTimer?.invalidate()
    releaseTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in
      guard let self = self, self.player == nil, self.ownsSession else { return }
      // Only release the plain playback session this plugin set up; never the hands-free .playAndRecord one.
      guard AVAudioSession.sharedInstance().category == .playback else {
        self.ownsSession = false
        return
      }
      self.ownsSession = false
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
}
