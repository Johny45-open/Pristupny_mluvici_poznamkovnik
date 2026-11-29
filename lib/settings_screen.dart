import 'dart:async';

import 'package:flutter/material.dart';

import 'app_settings.dart';
import 'tts_service.dart';

/// Obrazovka nastavení aplikace.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Stav běžící čtečky podle stejné detekce, jakou používá
  /// [TtsService] pro rozhodování o cestě hlášky.
  /// null = ještě se zjišťuje.
  bool? get _screenReaderActive => TtsService.instance.screenReaderActive;

  ScreenReaderMode get _mode => AppSettings.instance.screenReaderMode;

  @override
  void initState() {
    super.initState();
    _refreshScreenReaderStatus();
  }

  Future<void> _refreshScreenReaderStatus() async {
    await TtsService.instance.ensureInitialized();
    await TtsService.instance.refreshScreenReaderState();
    if (mounted) setState(() {});
  }

  Future<void> _setMode(ScreenReaderMode mode) async {
    AppSettings.instance.setScreenReaderMode(mode);
    // Stejně jako kalkulačka: po změně režimu znovu zjistit stav čtečky.
    unawaited(TtsService.instance.refreshScreenReaderState());
    setState(() {});
    await TtsService.instance.speak('Režim čtečky: ${_modeName(mode)}');
  }

  String _modeName(ScreenReaderMode mode) => switch (mode) {
        ScreenReaderMode.auto => 'automaticky',
        ScreenReaderMode.on => 'zapnuto',
        ScreenReaderMode.off => 'vypnuto',
      };

  String get _statusText {
    final active = _screenReaderActive;
    if (active == null) return 'Čtečka obrazovky: zjišťuji se…';
    return active
        ? 'Čtečka obrazovky: aktivní'
        : 'Čtečka obrazovky: neaktivní';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Nastavení')),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: const Text('Režim čtečky obrazovky'),
                ),
                const SizedBox(height: 8),
                SegmentedButton<ScreenReaderMode>(
                  segments: const [
                    ButtonSegment(
                      value: ScreenReaderMode.auto,
                      label: Text('Automaticky'),
                    ),
                    ButtonSegment(
                      value: ScreenReaderMode.on,
                      label: Text('Zapnuto'),
                    ),
                    ButtonSegment(
                      value: ScreenReaderMode.off,
                      label: Text('Vypnuto'),
                    ),
                  ],
                  selected: {_mode},
                  showSelectedIcon: false,
                  onSelectionChanged: (selected) =>
                      unawaited(_setMode(selected.first)),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Automaticky: když běží čtečka obrazovky (např. TalkBack), '
                  'hlášky aplikace jí; když neběží, čte je vestavěný hlas. '
                  'Zapnuto: hlášky se vždy předají čtečce. '
                  'Vypnuto: hlášky vždy čte vestavěný hlas.',
                ),
                const SizedBox(height: 8),
                Text(
                  _statusText,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
