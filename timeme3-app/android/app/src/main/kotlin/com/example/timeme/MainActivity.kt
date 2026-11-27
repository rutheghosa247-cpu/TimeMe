package com.example.timeme

import android.speech.tts.TextToSpeech
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.timeme/navigation-speech"
    private var textToSpeech: TextToSpeech? = null
    private var speechReady = false
    private var queuedSpeech: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val phrase = call.arguments as? String
                        if (phrase.isNullOrBlank()) {
                            result.error("invalid_text", "Speech text is empty", null)
                        } else {
                            speak(phrase)
                            result.success(null)
                        }
                    }
                    "stop" -> {
                        queuedSpeech = null
                        textToSpeech?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun speak(phrase: String) {
        val tts = textToSpeech
        if (tts == null || !speechReady) {
            queuedSpeech = phrase
            if (tts == null) {
                textToSpeech = TextToSpeech(this) { status ->
                    val engine = textToSpeech
                    if (status == TextToSpeech.SUCCESS && engine != null) {
                        speechReady = true
                        engine.language = Locale.getDefault()
                        queuedSpeech?.let {
                            queuedSpeech = null
                            engine.speak(it, TextToSpeech.QUEUE_FLUSH, null, "timeme-navigation")
                        }
                    } else {
                        queuedSpeech = null
                    }
                }
            }
            return
        }
        tts.speak(phrase, TextToSpeech.QUEUE_FLUSH, null, "timeme-navigation")
    }

    override fun onDestroy() {
        textToSpeech?.stop()
        textToSpeech?.shutdown()
        textToSpeech = null
        speechReady = false
        super.onDestroy()
    }
}
