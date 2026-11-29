import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'accessibility_bridge.dart';
import 'app_settings.dart';

/// Jednoinstanční služba pro předčítání textu.
///
/// Na Androidu předá hlášku čtečce obrazovky, pokud běží; jinak použije
/// vestavěný hlas TTS přes [FlutterTts].
/// Na Windows používá UIA notifikační událost pro čtení přes NVDA/Narrator,
/// s fallbackem na FlutterTts.
class TtsService {
  TtsService._();

  static final TtsService instance = TtsService._();

  late final FlutterTts _flutterTts;
  late final AccessibilityBridge _accessibility;

  bool _initialized = false;

  /// Inicializuje hlasové nastavení a platformní most.
  /// Při prvním volání se nastaví jazyk na cs-CZ atd.
  Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      _flutterTts = FlutterTts();
      await _flutterTts.setLanguage('cs-CZ');
      await _flutterTts.setSpeechRate(0.5);
      await _flutterTts.setVolume(1.0);
    } catch (_) {
      // FlutterTts není na této platformě dostupný —
      // speak() se pokusí o nativní most (NVDA/TalkBack)
      // nebo zůstane bez hlášení.
    }
    _accessibility = AccessibilityBridge();
    _initialized = true;
  }

  /// Předčítá [text] čtečkou obrazovky nebo vestavěným TTS hlasem.
  ///
  /// Pokud je v nastavení povoleno „Hlášení přes čtečku", pokusí se
  /// hlášku doručit běžící čtečce (TalkBack na Androidu, NVDA na Windows).
  /// Pokud se nepodaří nebo není aktivní, přečte vestavěný hlas.
  Future<void> speak(String text) async {
    await ensureInitialized();

    if (AppSettings.instance.useScreenReaderAnnouncements) {
      if (defaultTargetPlatform == TargetPlatform.android) {
        if (await _accessibility.screenReaderActive()) {
          final success = await _accessibility.announce(text);
          if (success) return;
        }
      } else if (defaultTargetPlatform == TargetPlatform.windows) {
        final success = await _accessibility.announce(text);
        if (!success) {
          try {
            await _flutterTts.speak(text);
          } catch (_) {
            // FlutterTts není na této platformě nainstalován,
            // nehledejme vestavěný hlas (pouze logujeme).
          }
        }
      }
    }

    // Výchozí TTS hlas pro ostatní případy.
    try {
      await _flutterTts.speak(text);
    } catch (_) {
      // FlutterTts není na této platformě nainstalován – ignorujeme.
    }
  }
}
