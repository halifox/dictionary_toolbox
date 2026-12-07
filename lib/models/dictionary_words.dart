import '../generated/dictionary_api.g.dart';
import 'dictionary_change.dart';
import 'online_library.dart';

typedef WordKey = (String, String?, String?);

extension DictionaryWord on TableEntryData {
  WordKey get key => (word, shortcut, locale);
  WordKey get originalKey => (word, originalCode ?? shortcut, locale);

  bool matches(String query) =>
      word.toLowerCase().contains(query) ||
      (shortcut ?? '').toLowerCase().contains(query);

  TableEntryData normalized() {
    final code = shortcut?.trim();
    final language = locale?.trim().replaceAll('-', '_');
    return TableEntryData(
      id: id,
      word: word.trim(),
      shortcut: code == null || code.isEmpty ? null : code,
      locale: language == null || language.isEmpty ? null : language,
      frequency: (frequency ?? 128).clamp(1, 255),
      originalCode: originalCode,
      originalWeight: originalWeight,
    );
  }
}

class BackupGroup {
  const BackupGroup(this.name, this.words, this.owned);

  final String name;
  final Set<WordKey> words;
  final Set<WordKey> owned;

  BackupGroup merge(BackupGroup newer) => BackupGroup(
    newer.name,
    {...words, ...newer.words},
    {...owned, ...newer.owned},
  );
}

class ImportPreview {
  ImportPreview({
    required this.title,
    required Iterable<TableEntryData> entries,
    this.sourceId,
    this.groups = const {},
    this.isBackup = false,
    this.failures = const [],
    this.onlineBackup = const OnlineLibrary(),
  }) {
    final unique = <WordKey, TableEntryData>{};
    final originals = <WordKey, TableEntryData>{};
    var duplicates = 0;
    var invalid = 0;
    for (final original in entries) {
      final entry = original.normalized();
      if (entry.word.isEmpty) {
        invalid++;
        continue;
      }
      final sourceMatch = originals[entry.originalKey];
      if (sourceMatch == null || sourceMatch.frequency! < entry.frequency!) {
        originals[entry.originalKey] = entry;
      }
      final previous = unique[entry.key];
      if (previous != null) {
        duplicates++;
        if (previous.frequency! >= entry.frequency!) continue;
      }
      unique[entry.key] = entry;
    }
    words = List.unmodifiable(unique.values);
    sourceRows = List.unmodifiable(originals.values);
    duplicateCount = duplicates;
    invalidCount = invalid;
  }

  final String title;
  final String? sourceId;
  final Map<String, BackupGroup> groups;
  final bool isBackup;
  final List<String> failures;
  final OnlineLibrary onlineBackup;
  late final List<TableEntryData> words;
  late final List<TableEntryData> sourceRows;
  late final int duplicateCount;
  late final int invalidCount;

  List<TableEntryData> alternatives(Map<WordKey, int> ids) {
    final projected = {for (final row in words) row.key: row.originalKey};
    return [
      for (final row in sourceRows)
        if (row.originalKey != projected[row.key] && ids[row.key] != null)
          dictionaryWordWithId(row, ids[row.key]!),
    ];
  }
}

class InstallResult {
  const InstallResult(this.inserted, this.existing);

  final int inserted;
  final int existing;
}
