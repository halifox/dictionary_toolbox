import '../generated/dictionary_api.g.dart';

typedef WordKey = (String, String?, String?);

extension DictionaryWord on TableEntryData {
  WordKey get key => (word, shortcut, locale);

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
    this.legacyCategory,
    this.groups = const {},
    this.isBackup = false,
    this.failures = const [],
  }) {
    final unique = <WordKey, TableEntryData>{};
    var duplicates = 0;
    var invalid = 0;
    for (final original in entries) {
      final entry = original.normalized();
      if (entry.word.isEmpty) {
        invalid++;
        continue;
      }
      final previous = unique[entry.key];
      if (previous != null) {
        duplicates++;
        if (previous.frequency! >= entry.frequency!) continue;
      }
      unique[entry.key] = entry;
    }
    words = List.unmodifiable(unique.values);
    duplicateCount = duplicates;
    invalidCount = invalid;
  }

  final String title;
  final String? sourceId;
  final String? legacyCategory;
  final Map<String, BackupGroup> groups;
  final bool isBackup;
  final List<String> failures;
  late final List<TableEntryData> words;
  late final int duplicateCount;
  late final int invalidCount;
}

class InstallResult {
  const InstallResult(this.inserted, this.existing);

  final int inserted;
  final int existing;
}
