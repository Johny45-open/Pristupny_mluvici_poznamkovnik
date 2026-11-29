import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

/// Režim spolupráce s čtečkou obrazovky.
///
/// Určuje, kam se posílají hlasové hlášky aplikace.
enum ScreenReaderMode {
  /// Automaticky: když běží čtečka obrazovky (TalkBack, NVDA),
  /// hlášky jí; když neběží, čte je vestavěný hlas. Dokud se
  /// detekce nedoběhne, aplikace raději mlčí, aby hlas aplikace
  /// a čtečka nečetly totéž současně.
  auto,

  /// Vždy předat hlášku čtečce obrazovky (i kdyby zrovna neběžela).
  on,

  /// Vždy vestavěný hlas; čtečka obrazovky se ignoruje.
  off,
}

/// Nastavení aplikace.
///
/// Hodnoty se vedou v paměti (nahý přístup přes [instance]) a
/// asynchronně šetří do trvalého úložiště, aby přežily restart aplikace.
class AppSettings {
  AppSettings._();

  static final AppSettings instance = AppSettings._();

  static const String _keyScreenReaderMode = 'screenReaderMode';

  /// Starší klíč jednoduchého přepínače „Hlášení přes čtečku“.
  static const String _keyLegacyAnnouncements = 'screenReaderAnnouncements';

  ScreenReaderMode _screenReaderMode = ScreenReaderMode.auto;

  /// Režim čtečky obrazovky – viz [ScreenReaderMode].
  ScreenReaderMode get screenReaderMode => _screenReaderMode;

  void setScreenReaderMode(ScreenReaderMode value) {
    _screenReaderMode = value;
    unawaited(_persist());
  }

  /// Načte nastavení z trvalého úložiště (volá se při startu aplikace).
  ///
  /// Starší uložený přepínač se převede bez ztráty chování:
  /// zapnuto = automaticky, vypnuto = vypnuto. Kdo si nastavení
  /// nikdy neměnil, dostane výchozí režim automaticky.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_keyScreenReaderMode);
      if (stored != null) {
        _screenReaderMode = ScreenReaderMode.values.firstWhere(
          (mode) => mode.name == stored,
          orElse: () => ScreenReaderMode.auto,
        );
        return;
      }
      final legacy = prefs.getBool(_keyLegacyAnnouncements);
      if (legacy != null) {
        _screenReaderMode =
            legacy ? ScreenReaderMode.auto : ScreenReaderMode.off;
      }
    } catch (_) {
      // Úložiště není k dispozici (např. ve testech),
      // zůstává hodnota v paměti.
    }
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyScreenReaderMode, _screenReaderMode.name);
    } catch (_) {
      // Uložit se nepodařilo, nastavení zůstává alespoň v paměti.
    }
  }
}
