import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'accessibility_bridge.dart';
import 'announcer.dart';
import 'app_settings.dart';

/// Jednoinstanční služba pro předčítání textu.
///
/// Chování řídí režim čtečky obrazovky ([ScreenReaderMode]),
/// stejně jako mluvící kalkulačka:
///  • `off` – vždy vestavěný hlas,
///  • `on` – vždy čtečka obrazovky,
///  • `auto` – podle skutečné detekce běžící čtečky; dokud
///    detekce nedoběhne, služba raději mlčí, aby hlas aplikace
///    a čtečka nečetly totéž současně.
///
/// Hláška pro čtečku jde vždy jen jedním kanálem:
///  • Windows – nativní UIA notifikační událost (NVDA, Narrator),
///  • Android a ostatní platformy – skrytá živá oblast ([Announcer]).
class TtsService {
  TtsService._();

  static final TtsService instance = TtsService._();

  late final FlutterTts _flutterTts;
  late final AccessibilityBridge _accessibility;

  bool _initialized = false;

  /// Poslední známý výsledek detekce čtečky;
  /// null = zatím neznámý (detekce ještě nedoběhla).
  bool? _screenReaderActive;

  /// Pořadové číslo detekce – starší výsledek nesmí přepsat novější
  /// (nativní událost je vždy novější než probíhající jednorázový dotaz).
  int _refreshSeq = 0;

  /// Poslední známý stav běžící čtečky obrazovky.
  /// null = ještě se zjišťuje (stav ukazuje i obrazovka nastavení).
  bool? get screenReaderActive => _screenReaderActive;

  /// Inicializuje hlasové nastavení, platformní most
  /// a spustí úvodní detekci čtečky obrazovky.
  Future<void> ensureInitialized() async {
    if (_initialized) return;
    try {
      _flutterTts = FlutterTts();
      await _flutterTts.setLanguage('cs-CZ');
      await _flutterTts.setSpeechRate(0.5);
      await _flutterTts.setVolume(1.0);
    } catch (_) {
      // FlutterTts není na této platformě dostupný —
      // hlášky pak buď převezme čtečka, nebo zůstanou němé.
    }
    _accessibility = AccessibilityBridge();
    _initialized = true;
    _listenForScreenReaderChanges();
    unawaited(_refreshScreenReaderState());
  }

  /// Znovu zjistí, jestli právě běží čtečka obrazovky.
  ///
  /// Volá se při startu aplikace, po změně režimu a po návratu
  /// aplikace do popředí – všude tam, kde se stav mohl změnit.
  Future<void> refreshScreenReaderState() => _refreshScreenReaderState();

  Future<void> _refreshScreenReaderState() async {
    final seq = ++_refreshSeq;
    final active = await _accessibility.screenReaderActive();
    if (seq != _refreshSeq) return; // mezitím přišel novější výsledek
    _screenReaderActive = active;
  }

  /// Sleduje nativní události o zapnutí/vypnutí čtečky (Android).
  /// Předplatné žije po celou dobu běhu aplikace (služba je singleton).
  void _listenForScreenReaderChanges() {
    final stream = _accessibility.watchScreenReaderState();
    if (stream == null) return;
    stream.listen(
      (enabled) {
        _refreshSeq++;
        _screenReaderActive = enabled;
      },
      onError: (Object error) {
        debugPrint('Chyba událostí přístupnosti: $error');
        unawaited(_refreshScreenReaderState());
      },
    );
  }

  /// Stav detekce pro rozhodování v režimu `auto`.
  ///
  /// Počká na první detekci nejvýše 500 ms; nedoběhne-li,
  /// vrací null (neznámý stav → služba mlčí).
  Future<bool?> _currentScreenReaderActive() async {
    final cached = _screenReaderActive;
    if (cached != null) return cached;
    try {
      await refreshScreenReaderState()
          .timeout(const Duration(milliseconds: 500));
    } on TimeoutException {
      return null;
    }
    return _screenReaderActive;
  }

  /// Předčítá [text] podle aktuálního režimu čtečky obrazovky.
  Future<void> speak(String text) async {
    if (text.isEmpty) return;
    await ensureInitialized();

    switch (AppSettings.instance.screenReaderMode) {
      case ScreenReaderMode.off:
        await _speakWithTts(text);
      case ScreenReaderMode.on:
        await _announceToScreenReader(text);
      case ScreenReaderMode.auto:
        final active = await _currentScreenReaderActive();
        if (active == true) {
          await _announceToScreenReader(text);
        } else if (active == false) {
          await _speakWithTts(text);
        }
      // null = detekce ještě nedoběhla: raději mlčíme, aby
      // hlas aplikace a čtečka nečetly totéž současně.
    }
  }

  /// Doručí hlášku čtečce obrazovky – vždy jen tímto jedním kanálem.
  Future<void> _announceToScreenReader(String text) async {
    if (defaultTargetPlatform == TargetPlatform.windows) {
      // Windows: jediný kanál je nativní UIA notifikační událost.
      var delivered = await _accessibility.announce(text);
      if (!delivered) {
        // První volání selhalo – zkusit ještě jednou. Těsně po
        // návratu ze systémového dialogu může být okno ještě
        // neaktivní a doručení se může zpozdit.
        delivered = await _accessibility.announce(text);
      }
      if (delivered) return;
      // Selhalo i opakování. Na Windows živá oblast (Announcer) NVDA
      // stejně nečte – engine nikdy nepředává příznak live region do
      // UIA (viz shell/platform/common/accessibility_bridge.cc) –
      // proto hlášku nepřepínáme na druhý kanál a jen ji zapíšeme.
      debugPrint('Oznámení se nepodařilo doručit přes UIA: $text');
      return;
    }
    // Android a ostatní: skrytá živá oblast Semantics(liveRegion: true).
    Announcer.instance.announce(text);
  }

  /// Čte hlášku vestavěným TTS hlasem.
  Future<void> _speakWithTts(String text) async {
    try {
      await _flutterTts.speak(text);
    } catch (_) {
      // FlutterTts není na této platformě dostupný – ignorujeme.
    }
  }

  /// Vynuluje uložený výsledek detekce (používají testy).
  @visibleForTesting
  void resetScreenReaderDetection() {
    _refreshSeq++;
    _screenReaderActive = null;
  }
}
