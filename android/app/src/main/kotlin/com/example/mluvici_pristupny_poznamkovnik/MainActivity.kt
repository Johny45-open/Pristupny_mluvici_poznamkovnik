package com.example.mluvici_pristupny_poznamkovnik

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.mluvici_pristupny_poznamkovnik/accessibility"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "screenReaderActive" -> result.success(screenReaderActive())
                    "announce" -> result.success(
                        announceForScreenReader(call.argument<String>("text") ?: "")
                    )
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Vrátí true, pokud je na zařízení zapnutá čtečka obrazovky,
     * tedy přístupnost služba se slovní zpětnou vazbou (např. TalkBack).
     */
    private fun screenReaderActive(): Boolean {
        val manager =
            getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
                ?: return false
        if (!manager.isEnabled) return false
        val services = manager.getEnabledAccessibilityServiceList(
            AccessibilityServiceInfo.FEEDBACK_SPOKEN
        )
        return services.isNotEmpty()
    }

    /**
     * Preda hlasku [text] bezi ctecke obrazovky.
     * Na Androidu se spoleha na native live region podporu:
     * Semantics(liveRegion: true) → ACCESSIBILITY_LIVE_REGION_POLITE
     * → TalkBack automaticky prectze zmenu labelu sam.
     */
    private fun announceForScreenReader(text: String): Boolean {
        if (!screenReaderActive()) return false
        // Na API 36+ je announceForAccessibility deprecated,
        // proto se spoléhame na native live region podporu Flutter engine.
        true
    }
}
