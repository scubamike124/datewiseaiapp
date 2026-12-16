package com.datewise.ai

import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val background = Executors.newSingleThreadExecutor()
    private val ui = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var current: AudioTrack? = null
    private var utterance = -1

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "datewise/pcm_player")
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "voiceAssets" -> background.execute {
                    try {
                        val root = installPack()
                        ui.post { result.success(root.absolutePath) }
                    } catch (_: Exception) {
                        ui.post { result.error("assets", "Voice pack unavailable", null) }
                    }
                }
                "play" -> {
                    finishTrack(false)
                    try {
                        val wav = requireNotNull(call.argument<ByteArray>("wav"))
                        require(wav.size > 44 && wav.size % 2 == 0)
                        val rate = java.nio.ByteBuffer.wrap(wav).order(java.nio.ByteOrder.LITTLE_ENDIAN).getInt(24)
                        require(rate in 8000..96000)
                        val bytes = wav.size - 44
                        utterance = requireNotNull(call.argument<Int>("id"))
                        val track = AudioTrack.Builder()
                            .setAudioAttributes(AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
                            .setAudioFormat(AudioFormat.Builder().setSampleRate(rate)
                                .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                                .setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build())
                            .setTransferMode(AudioTrack.MODE_STATIC)
                            .setBufferSizeInBytes(bytes).build()
                        current = track
                        require(track.write(wav, 44, bytes) == bytes)
                        track.setPlaybackPositionUpdateListener(object : AudioTrack.OnPlaybackPositionUpdateListener {
                            override fun onMarkerReached(t: AudioTrack) {
                                if (t === current) finishTrack(true)
                            }
                            override fun onPeriodicNotification(t: AudioTrack) {}
                        }, ui)
                        require(track.setNotificationMarkerPosition(bytes / 2) == AudioTrack.SUCCESS)
                        track.play()
                        ui.postDelayed({
                            if (track === current) finishTrack(track.playbackHeadPosition >= bytes / 2)
                        }, 2000L + 500L * bytes / rate)
                        result.success(0.0)
                    } catch (_: Exception) {
                        finishTrack(false)
                        result.error("play", "Playback unavailable", null)
                    }
                }
                "stop", "yieldSession" -> {
                    finishTrack(false)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun finishTrack(completed: Boolean) {
        val track = current ?: return
        current = null
        track.release()
        channel?.invokeMethod("ended", mapOf("id" to utterance, "completed" to completed))
    }

    override fun onStop() {
        finishTrack(false)
        super.onStop()
    }

    override fun cleanUpFlutterEngine(engine: FlutterEngine) {
        finishTrack(false)
        channel?.setMethodCallHandler(null)
        channel = null
        background.shutdown()
        super.cleanUpFlutterEngine(engine)
    }

    // The ONNX runtime needs files. Copy only hash-pinned model assets, never user data.
    private fun installPack(): File {
        val root = File(noBackupFilesDir, "voices")
        for ((name, expected) in voiceFiles) {
            val dest = File(root, name)
            if (dest.isFile && digest(dest) == expected) continue
            val parent = requireNotNull(dest.parentFile)
            check(parent.isDirectory || parent.mkdirs())
            val tmp = File.createTempFile("pack", ".part", parent)
            try {
                assets.open("flutter_assets/assets/voices/$name").use { input ->
                    tmp.outputStream().use { input.copyTo(it) }
                }
                check(digest(tmp) == expected && tmp.renameTo(dest))
            } finally {
                tmp.delete()
            }
        }
        return root
    }

    private fun digest(file: File): String {
        val sha = MessageDigest.getInstance("SHA-256")
        file.inputStream().buffered().use { stream ->
            val buffer = ByteArray(65536)
            while (true) {
                val n = stream.read(buffer)
                if (n < 0) break
                sha.update(buffer, 0, n)
            }
        }
        return sha.digest().joinToString("") { "%02x".format(it) }
    }

    private val voiceFiles = mapOf(
        "supertonic-3/duration_predictor.int8.onnx" to "c3eb91414d5ff8a7a239b7fe9e34e7e2bf8a8140d8375ffb14718b1c639325db",
        "supertonic-3/text_encoder.int8.onnx" to "c7befd5ea8c3119769e8a6c1486c4edc6a3bc8365c67621c881bbb774b9902ff",
        "supertonic-3/tts.json" to "42078d3aef1cd43ab43021f3c54f47d2d75ceb4e75f627f118890128b06a0d09",
        "supertonic-3/unicode_indexer.bin" to "8402ca48e5189a8950138580b0fff64db6f072f24ac07cd54ba8b2fbb9883b30",
        "supertonic-3/vector_estimator.int8.onnx" to "20cd86fa5c6effedfda0e7cffe5b0569ca401c440a0c3a1d72bf39286c0db3fd",
        "supertonic-3/vocoder.int8.onnx" to "e923d60f53f95eb1ce235f1dc33ec56d9c057823c96fa6f8acf98f32b0da6152",
        "supertonic-3/voice.bin" to "67d5209b0ee8ce6c74105ffbe12fe6a7628aea3b4ba2fcb308a4a67938a93ce8",
    )
}
