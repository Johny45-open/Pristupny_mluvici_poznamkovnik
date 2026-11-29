import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Most na nativní přístupnost (Android + Windows).
///
/// Na Androidu slouží k:
///   • detekci běžící čtečky (TalkBack),
///   • předání hlášky do MainActivity.kt.
///
/// Na Windows slouží k:
///   • detekci běžící čtečky (NVDA, Narrator),
///   • předání hlášky přes UIA notifikační událost (UiaRaiseNotificationEvent).
class AccessibilityBridge {
  static const MethodChannel _channel =
      MethodChannel('com.example.mluvici_pristupny_poznamkovnik/accessibility');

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
}
