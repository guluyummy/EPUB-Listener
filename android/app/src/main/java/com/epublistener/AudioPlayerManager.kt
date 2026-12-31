package com.epublistener

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import java.io.File
import java.util.Locale
import java.util.UUID

/**
 * Native Android audio player supporting Rust-synthesized Kokoro INT8 WAV buffers
 * via `MediaPlayer` + zero-config `TextToSpeech` fallback.
 */
class AudioPlayerManager(
    private val context: Context,
    private val onSentenceFinished: () -> Unit,
) {
    private var mediaPlayer: MediaPlayer? = null
    private var activeTempFile: File? = null
    private var systemTts: TextToSpeech? = null
    private var systemTtsReady = false
    private var isPaused = false

    init {
        systemTts = TextToSpeech(context) { status ->
            if (status == TextToSpeech.SUCCESS) {
                systemTtsReady = true
                systemTts?.language = Locale.SIMPLIFIED_CHINESE
                systemTts?.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
                    override fun onStart(utteranceId: String?) {}
                    override fun onDone(utteranceId: String?) {
                        if (!isPaused) onSentenceFinished()
                    }
                    @Deprecated("Deprecated in Java")
                    override fun onError(utteranceId: String?) {}
                })
            }
        }
    }

    fun playWavBytes(wavBytes: ByteArray, playbackRate: Float = 1.0f) {
        stopInternal()
        isPaused = false
        val tmp = File(context.cacheDir, "kokoro_${UUID.randomUUID()}.wav")
        tmp.writeBytes(wavBytes)
        activeTempFile = tmp

        val clampedRate = playbackRate.coerceIn(0.5f, 2.5f)
        val player = MediaPlayer().apply {
            setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_MEDIA)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                    .build()
            )
            setDataSource(tmp.absolutePath)
            setOnCompletionListener {
                cleanupTemp()
                if (!isPaused) onSentenceFinished()
            }
            prepare()
            if (kotlin.math.abs(clampedRate - 1.0f) >= 0.01f) {
                runCatching {
                    playbackParams = playbackParams.setSpeed(clampedRate)
                }
            }
            start()
        }
        mediaPlayer = player
    }

    fun speakSystem(text: String, speed: Float) {
        stopInternal()
        isPaused = false
        if (!systemTtsReady) return
        systemTts?.setSpeechRate(speed.coerceIn(0.5f, 2.5f))
        systemTts?.speak(text, TextToSpeech.QUEUE_FLUSH, null, UUID.randomUUID().toString())
    }

    fun pause() {
        isPaused = true
        mediaPlayer?.takeIf { it.isPlaying }?.pause()
        systemTts?.stop()
    }

    fun resume(): Boolean {
        val player = mediaPlayer ?: return false
        if (isPaused) {
            isPaused = false
            player.start()
            return true
        }
        return false
    }

    fun stop() {
        stopInternal()
    }

    fun release() {
        stopInternal()
        systemTts?.shutdown()
        systemTts = null
    }

    private fun stopInternal() {
        isPaused = false
        mediaPlayer?.run {
            runCatching { stop() }
            runCatching { release() }
        }
        mediaPlayer = null
        systemTts?.stop()
        cleanupTemp()
    }

    private fun cleanupTemp() {
        activeTempFile?.delete()
        activeTempFile = null
    }
}
