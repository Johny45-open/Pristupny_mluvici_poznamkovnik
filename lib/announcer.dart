import 'package:flutter/widgets.dart';

/// Drží aktuální hlášení pro skrytou živou oblast (live region).
///
/// Živá oblast je sémantický uzel, který čtečka obrazovky
/// (např. TalkBack) přečte při změně popisku. Text hlášení
/// je v paměti a doručuje se platformní přístupnostní vrstvě
/// přes sémantiku.
class Announcer extends ChangeNotifier {
  Announcer._internal();

  static final Announcer instance = Announcer._internal();

  /// Znak nulové šířky, který čtečka nepřečte,
  /// ale sémantický popisek se díky němu změní.
  static const String _repeatMarker = '\u200b';

  String _text = '';

  /// Aktuální text hlášení, jaký je v živé oblasti.
  String get text => _text;

  /// Při stejném textu se střídá přípona nulové šířky,
  /// aby sémantický „label“ byl pokaždé jiný a čtečka
  /// přečetla i opakovanou hlášku.
  bool _alternate = false;

  /// Oznámí [value] v živé oblasti.
  ///
  /// Oproti běžnému ValueNotifier se spouští i při stejném textu,
  /// protože střídá příponu nulové šířky a čtečka tak
  /// přečte i opakování stejné hlášky.
  void announce(String value) {
    _alternate = !_alternate;
    _text = _alternate ? '$value$_repeatMarker' : value;
    notifyListeners();
  }

  /// Vynuluje aktuální hlášení (používají hlavně testy).
  void reset() {
    _text = '';
    _alternate = false;
    notifyListeners();
  }
}

/// Skrytá živá oblast, která čtečce obrazovky oznamuje hlášení.
///
/// Vizuálně se nezobrazuje — je umístěna mimo viditelnou oblast
/// (levý horní roh −10 px) a má nulovou šířku/výšku. Sémantický uzel
/// s liveRegion: true zůstává ve stromu přístupnosti; TalkBack
/// (Android) reaguje na změnu labelu okamžitě.
///
/// Tento widget NESMÍ být obalen Opacity(opacity: 0),
/// protože by tím vypadl ze stromu přístupnosti.
class LiveAnnouncementRegion extends StatelessWidget {
  const LiveAnnouncementRegion({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: -10,
      top: -10,
      // Rozměry nulové widget nezabírá místo na obrazovce.
      child: IgnorePointer(
        ignoring: true,
        child: AnimatedBuilder(
          animation: Announcer.instance,
          builder: (context, _) => Semantics(
            key: const ValueKey('live-announcement-region'),
            liveRegion: true,
            label: Announcer.instance.text,
            child: Container(width: 0, height: 0, color: Color(0x00000000)),
          ),
        ),
      ),
    );
  }
}

/// Widget obalující aplikaci s integrovanou živou oblastí.
///
/// Používá se jako [builder] v MaterialApp a zaručuje, že
/// LiveAnnouncementRegion je součástí stromu bez Opacity(opacity: 0).
class LiveRegionWrapper extends StatelessWidget {
  const LiveRegionWrapper({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        child,
        const LiveAnnouncementRegion(),
      ],
    );
  }
}
