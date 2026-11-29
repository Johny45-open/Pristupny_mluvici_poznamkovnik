package com.example.mluvici_pristupny_poznamkovnik

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.view.accessibility.AccessibilityManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.mluvici_pristupny_poznamkovnik/accessibility"
    private val eventsChannelName =
        "com.example.mluvici_pristupny_poznamkovnik/accessibility_events"

    private val mainHandler = Handler(Looper.getMainLooper())

    private var accessibilityManager: AccessibilityManager? = null
    private var touchExplorationListener:
        AccessibilityManager.TouchExplorationStateChangeListener? = null
    private var accessibilityEventSink: EventChannel.EventSink? = null
    private var accessibilityListenerGeneration = 0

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
        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            eventsChannelName,
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                stopAccessibilityUpdates()

                val manager =
                    getSystemService(Context.ACCESSIBILITY_SERVICE) as AccessibilityManager
                val generation = accessibilityListenerGeneration
                accessibilityManager = manager
                accessibilityEventSink = events

                val listener =
                    AccessibilityManager.TouchExplorationStateChangeListener { enabled ->
                        mainHandler.post {
                            if (generation == accessibilityListenerGeneration &&
                                accessibilityEventSink === events
                            ) {
                                events.success(enabled)
                            }
                        }
                    }
                touchExplorationListener = listener
                manager.addTouchExplorationStateChangeListener(listener)
                events.success(manager.isTouchExplorationEnabled)
            }

            override fun onCancel(arguments: Any?) {
                stopAccessibilityUpdates()
            }
        })
    }

    override fun onDestroy() {
        stopAccessibilityUpdates()
        super.onDestroy()
    }

    /**
     * Odpoji posluchače událostí o stavu průzkumu dotyky (TalkBack).
     */
    private fun stopAccessibilityUpdates() {
        accessibilityListenerGeneration++
        accessibilityEventSink = null

        val manager = accessibilityManager
        val listener = touchExplorationListener
        if (manager != null && listener != null) {
            manager.removeTouchExplorationStateChangeListener(listener)
        }
        touchExplorationListener = null
        accessibilityManager = null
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
     * Na Androidu se spolehame na native live region podporu:
     * Semantics(liveRegion: true) → ACCESSIBILITY_LIVE_REGION_POLITE
     * → TalkBack automaticky precte zmenu labelu sam.
     */
    private fun announceForScreenReader(text: String): Boolean {
        if (!screenReaderActive()) return false
        // Na API 36+ je announceForAccessibility deprecated,
        // proto se spoléhame na native live region podporu Flutter engine.
        return true
    }
}
