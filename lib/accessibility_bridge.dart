import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Most na nativní přístupnost (Android + Windows).
///
/// Na Androidu slouží k:
///   • detekci běžící čtečky (TalkBack),
///   • živému proudu událostí o zapnutí/vypnutí čtečky,
///   • předání hlášky do MainActivity.kt.
///
/// Na Windows slouží k:
///   • detekci běžící čtečky (NVDA, Narrator),
///   • předání hlášky přes UIA notifikační událost (UiaRaiseNotificationEvent).
class AccessibilityBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.mluvici_pristupny_poznamkovnik/accessibility');

  static const EventChannel _eventsChannel = EventChannel(
    'com.example.mluvici_pristupny_poznamkovnik/accessibility_events',
  );

  bool get _isSupported =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.windows;

  /// Vrátí true, pokud na zařízení běží čtečka obrazovky.
  Future<bool> screenReaderActive() async {
    if (!_isSupported) return false;
    try {
      final result = await _channel.invokeMethod<bool>('screenReaderActive');
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Předá hlášku [text] běžící čtečce obrazovky.
  /// Vrátí false, když předání nebylo možné.
  Future<bool> announce(String text) async {
    if (!_isSupported) return false;
    try {
      final result = await _channel.invokeMethod<bool>('announce', {'text': text});
      return result ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Obnoví nativní fokus okna aplikace na Windows po návratu ze systémového dialogu.
  Future<void> restoreFocus() async {
    if (defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      final restored = await _channel.invokeMethod<bool>('restoreFocus');
      if (restored == false) {
        // Nativní strana hlásí, že po provedení neplatí: hlavní okno
        // je foreground a fokus leží na okně Flutter pohledu.
        debugPrint('Obnovení klávesnicového fokusu se nezdařilo.');
      }
    } on MissingPluginException {
      // Ignorujeme v testech nebo na nepodporovaných platformách.
    } on PlatformException {
      // Ignorujeme chybu platformy.
    }
  }

  /// Živý proud stavu čtečky obrazovky (true = zapnuta) z nativní vrstvy.
  ///
  /// Na Androidu přicházejí události ve chvíli, kdy někdo čtečku
  /// zapne nebo vypne. Na Windows a ostatních platformách vrací
  /// null – tam se stav zjišťuje jednorázově přes [screenReaderActive].
  Stream<bool>? watchScreenReaderState() {
    if (defaultTargetPlatform != TargetPlatform.android) return null;
    return _eventsChannel.receiveBroadcastStream().cast<bool>();
  }
}
