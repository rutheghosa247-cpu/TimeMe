package com.example.timeme

import android.content.ComponentName
import android.content.pm.PackageManager
import android.os.Build
import android.speech.tts.TextToSpeech
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.timeme/navigation-speech"
    private val appIconChannelName = "com.example.timeme/app-icon"
    private var textToSpeech: TextToSpeech? = null
    private var speechReady = false
    private var queuedSpeech: String? = null

    /** Icon the app's theme asks for; applied when the user leaves the app. */
    private var wantDarkIcon: Boolean? = null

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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, appIconChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setDarkMode" -> {
                        val dark = call.arguments as? Boolean
                        if (dark == null) {
                            result.error("invalid_argument", "Expected true or false", null)
                        } else {
                            wantDarkIcon = dark
                            applyLaunchScreen(dark)
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onStop() {
        super.onStop()
        // Swap the launcher icon only once TimeMe is in the background:
        // switching launcher entries makes the launcher refresh, which should
        // not happen while the user is in the app.
        wantDarkIcon?.let { applyLauncherIcon(it) }
    }

    /**
     * Makes the next launch screen use the app's palette even when the app's
     * dark-mode setting differs from the phone's (Android 13+ remembers it;
     * older versions follow the phone's setting).
     */
    private fun applyLaunchScreen(dark: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return
        try {
            splashScreen.setSplashScreenTheme(
                if (dark) R.style.SplashTheme_Dark else R.style.SplashTheme_Light,
            )
        } catch (error: Exception) {
            Log.w("TimeMe", "Could not set the launch screen theme", error)
        }
    }

    /** Enables the launcher entry for [dark] and disables the other one. */
    private fun applyLauncherIcon(dark: Boolean) {
        val pm = packageManager
        val prefix = MainActivity::class.java.name.substringBeforeLast('.')
        val lightAlias = ComponentName(packageName, "$prefix.LauncherLight")
        val darkAlias = ComponentName(packageName, "$prefix.LauncherDark")
        // DEFAULT means "as in the manifest": light enabled, dark disabled.
        val lightOn = pm.getComponentEnabledSetting(lightAlias) !=
            PackageManager.COMPONENT_ENABLED_STATE_DISABLED
        val darkOn = pm.getComponentEnabledSetting(darkAlias) ==
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        if (lightOn == !dark && darkOn == dark) return
        val (enable, disable) = if (dark) darkAlias to lightAlias else lightAlias to darkAlias
        try {
            // Enable the new entry first so the app always has one.
            pm.setComponentEnabledSetting(
                enable,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            pm.setComponentEnabledSetting(
                disable,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        } catch (error: Exception) {
            Log.w("TimeMe", "Could not switch the launcher icon", error)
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
