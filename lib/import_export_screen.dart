import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'note.dart';
import 'note_file_gateway.dart';
import 'note_serialization.dart';
import 'tts_service.dart';

enum _StatusKind { info, success, error }

/// Obrazovka pro plně přístupný import a export poznámek.
class ImportExportScreen extends StatefulWidget {
  const ImportExportScreen({
    super.key,
    required this.notes,
    required this.onNotesChanged,
    this.fileGateway = const SystemNoteFileGateway(),
  });

  final List<Note> notes;
  final ValueChanged<List<Note>> onNotesChanged;
  final NoteFileGateway fileGateway;

  @override
  State<ImportExportScreen> createState() => _ImportExportScreenState();
}

class _ImportExportScreenState extends State<ImportExportScreen> {
  late List<Note> _currentNotes;
  NoteExportFormat _selectedFormat = NoteExportFormat.json;
  bool _busy = false;
  String? _statusMessage;
  _StatusKind _statusKind = _StatusKind.info;

  @override
  void initState() {
    super.initState();
    _currentNotes = List<Note>.from(widget.notes);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final count = _currentNotes.length;
      unawaited(
        TtsService.instance.speak(
          'Obrazovka import a export poznámek. '
          'Máte $count ${_notesNoun(count)}.',
        ),
      );
    });
  }

  String _notesNoun(int n) =>
      n == 1 ? 'poznámku' : (n >= 2 && n <= 4 ? 'poznámky' : 'poznámek');

  String _notesNounNominative(int n) =>
      n == 1 ? 'poznámka' : (n >= 2 && n <= 4 ? 'poznámky' : 'poznámek');

  Future<void> _setStatus(
    String message, {
    required _StatusKind kind,
  }) async {
    if (!mounted) return;
    setState(() {
      _statusMessage = message;
      _statusKind = kind;
    });
    await TtsService.instance.speak(message);
  }

  void _onFormatChanged(NoteExportFormat format) {
    if (_busy || _selectedFormat == format) return;
    setState(() {
      _selectedFormat = format;
    });
    final announcement = format == NoteExportFormat.json
        ? 'Vybrán formát JSON, úplná záloha.'
        : 'Vybrán formát čistý text.';
    unawaited(TtsService.instance.speak(announcement));
  }

  Future<void> _exportNotes() async {
    if (_busy) return;
    if (_currentNotes.isEmpty) {
      await _setStatus(
        'Nemáte žádné poznámky k exportu.',
        kind: _StatusKind.info,
      );
      return;
    }

    setState(() => _busy = true);
    try {
      await TtsService.instance.speak('Otevírám dialog pro uložení souboru.');

      final timestamp = DateFormat('yyyy-MM-dd_HH-mm').format(DateTime.now());
      final extension =
          _selectedFormat == NoteExportFormat.json ? 'json' : 'txt';
      final suggestedName = 'poznamky_$timestamp.$extension';

      final serialized = _selectedFormat == NoteExportFormat.json
          ? NoteSerializer.encodeJson(_currentNotes)
          : NoteSerializer.encodeTxt(_currentNotes);

      final outcome = await widget.fileGateway.saveTextFile(
        suggestedFileName: suggestedName,
        content: serialized,
        format: _selectedFormat,
      );

      if (!mounted) return;
      if (outcome.cancelled) {
        await _setStatus('Export byl zrušen.', kind: _StatusKind.info);
        return;
      }

      final count = _currentNotes.length;
      final fileName = outcome.fileName ?? suggestedName;
      await _setStatus(
        'Exportováno $count ${_notesNoun(count)} do souboru $fileName.',
        kind: _StatusKind.success,
      );
    } catch (error) {
      await _setStatus(
        'Export se nezdařil: $error',
        kind: _StatusKind.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _importNotes() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await TtsService.instance.speak(
        'Otevírám výběr souboru. Vyberte soubor JSON nebo TXT.',
      );

      final picked = await widget.fileGateway.pickAndReadTextFile();
      if (!mounted) return;
      if (picked == null) {
        await _setStatus('Import byl zrušen.', kind: _StatusKind.info);
        return;
      }

      final incoming = NoteSerializer.decodeAuto(
        raw: picked.content,
        fileName: picked.fileName,
      );

      ImportConflictStrategy strategy =
          ImportConflictStrategy.appendSkipDuplicates;

      if (_currentNotes.isNotEmpty) {
        final chosen = await _askConflictStrategy(incoming.length);
        if (!mounted) return;
        if (chosen == null) {
          await _setStatus('Import byl zrušen.', kind: _StatusKind.info);
          return;
        }
        strategy = chosen;
      }

      final merged = NoteSerializer.mergeNotes(
        existing: _currentNotes,
        incoming: incoming,
        strategy: strategy,
      );

      setState(() {
        _currentNotes = merged.notes;
      });
      widget.onNotesChanged(List<Note>.from(_currentNotes));

      final message = _buildImportSuccessMessage(merged, strategy);
      await _setStatus(message, kind: _StatusKind.success);
    } on NoteImportException catch (error) {
      await _setStatus(
        'Import se nezdařil: ${error.message}',
        kind: _StatusKind.error,
      );
    } catch (error) {
      await _setStatus(
        'Import se nezdařil: $error',
        kind: _StatusKind.error,
      );
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  String _buildImportSuccessMessage(
    MergeNotesResult result,
    ImportConflictStrategy strategy,
  ) {
    if (strategy == ImportConflictStrategy.replaceAll) {
      final count = result.addedCount;
      return 'Původní seznam byl nahrazen. Importováno $count ${_notesNoun(count)}.';
    }
    if (result.addedCount == 0 && result.skippedDuplicatesCount > 0) {
      final skipped = result.skippedDuplicatesCount;
      return 'Žádné nové poznámky nebyly přidány, '
          '$skipped ${_notesNounNominative(skipped)} už v seznamu existuje.';
    }
    if (result.skippedDuplicatesCount > 0) {
      final added = result.addedCount;
      final skipped = result.skippedDuplicatesCount;
      return 'Importováno $added ${_notesNoun(added)}, '
          '$skipped duplicitních přeskočeno.';
    }
    final added = result.addedCount;
    return 'Importováno $added ${_notesNoun(added)}.';
  }

  Future<ImportConflictStrategy?> _askConflictStrategy(int incomingCount) {
    unawaited(
      TtsService.instance.speak(
        'V souboru bylo nalezeno $incomingCount ${_notesNoun(incomingCount)}. '
        'Chcete je přidat ke stávajícím, nebo nahradit současný seznam?',
      ),
    );

    return showDialog<ImportConflictStrategy>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: Semantics(
            header: true,
            child: const Text('V seznamu už máte poznámky'),
          ),
          content: Text(
            'V souboru bylo nalezeno $incomingCount ${_notesNoun(incomingCount)}. '
            'Zvolte, jak se mají poznámky načíst:',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text('Zrušit'),
            ),
            Semantics(
              hint: 'Smaže všechny dosavadní poznámky a nahradí je souborem.',
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () => Navigator.of(dialogContext)
                    .pop(ImportConflictStrategy.replaceAll),
                child: const Text('Nahradit vše'),
              ),
            ),
            FilledButton(
              autofocus: true,
              onPressed: () => Navigator.of(dialogContext)
                  .pop(ImportConflictStrategy.appendSkipDuplicates),
              child: const Text('Přidat ke stávajícím'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = _currentNotes.length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Import a export'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_busy) ...[
            Semantics(
              label: 'Probíhá práce se souborem',
              child: const LinearProgressIndicator(),
            ),
            const SizedBox(height: 16),
          ],
          Text(
            'Aktuálně v poznámkovníku: $count ${_notesNoun(count)}.',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 20),
          Semantics(
            header: true,
            child: Text(
              'Export poznámek',
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 8),
          const Text('Vyberte formát souboru pro uložení poznámek:'),
          const SizedBox(height: 8),
          SegmentedButton<NoteExportFormat>(
            segments: const [
              ButtonSegment(
                value: NoteExportFormat.json,
                label: Text('JSON (záloha)'),
              ),
              ButtonSegment(
                value: NoteExportFormat.txt,
                label: Text('TXT (čistý text)'),
              ),
            ],
            selected: {_selectedFormat},
            showSelectedIcon: false,
            onSelectionChanged: (selected) => _onFormatChanged(selected.first),
          ),
          const SizedBox(height: 8),
          Text(
            _selectedFormat == NoteExportFormat.json
                ? 'JSON uloží celý obsah, stav splnění i datum vytvoření.'
                : 'TXT uloží každou poznámku na jeden řádek jako čitelný text.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: _busy ? null : () => unawaited(_exportNotes()),
            icon: const Icon(Icons.upload_file),
            label: const Text('Exportovat poznámky'),
          ),
          const SizedBox(height: 28),
          Semantics(
            header: true,
            child: Text(
              'Import poznámek',
              style: theme.textTheme.titleLarge,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Načte poznámky ze souboru JSON nebo TXT. '
            'Pokud už poznámky máte, můžete je bezpečně přidat nebo nahradit.',
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            onPressed: _busy ? null : () => unawaited(_importNotes()),
            icon: const Icon(Icons.download),
            label: const Text('Importovat poznámky ze souboru'),
          ),
          if (_statusMessage != null) ...[
            const SizedBox(height: 24),
            _StatusCard(
              message: _statusMessage!,
              kind: _statusKind,
            ),
          ],
        ],
      ),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.message,
    required this.kind,
  });

  final String message;
  final _StatusKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bgColor, fgColor, icon) = switch (kind) {
      _StatusKind.success => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
          Icons.check_circle_outline,
        ),
      _StatusKind.error => (
          scheme.errorContainer,
          scheme.onErrorContainer,
          Icons.error_outline,
        ),
      _StatusKind.info => (
          scheme.surfaceContainerHighest,
          scheme.onSurface,
          Icons.info_outline,
        ),
    };

    return Semantics(
      container: true,
      label: 'Stav operace: $message',
      child: ExcludeSemantics(
        child: Card(
          color: bgColor,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: fgColor),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context)
                        .textTheme
                        .bodyLarge
                        ?.copyWith(color: fgColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
