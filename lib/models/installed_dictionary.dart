import '../generated/dictionary_api.g.dart';
import 'dictionary_change.dart';
import 'dictionary_source.dart';
import 'dictionary_words.dart';

List<TableEntryData> originalRowsForExport(
  List<TableEntryData> words,
  List<InstalledDictionary> groups,
) {
  final native = {for (final word in words) word.id: word};
  final originals = <int, Map<WordKey, TableEntryData>>{};
  for (final group in groups) {
    for (final entry in group.sourceWords.entries) {
      final word = native[entry.key];
      final baseline = entry.value;
      if (word != null &&
          word.key == baseline.key &&
          word.normalized().frequency == baseline.frequency &&
          (baseline.originalCode != null || baseline.originalWeight != null)) {
        originals.putIfAbsent(entry.key, () => {})[baseline.originalKey] =
            baseline;
      }
    }
    for (final row in group.sourceAlternatives) {
      final id = row.id;
      final baseline = group.sourceWords[id];
      final word = native[id];
      if (id != null &&
          baseline != null &&
          word != null &&
          word.key == baseline.key &&
          word.normalized().frequency == baseline.frequency) {
        originals.putIfAbsent(id, () => {})[row.originalKey] = row;
      }
    }
  }
  return [
    for (final word in words)
      if (originals[word.id] case final Map<WordKey, TableEntryData> matched)
        ...matched.values
      else
        word,
  ];
}

class InstalledDictionary {
  InstalledDictionary({
    required this.id,
    required this.name,
    required this.wordIds,
    required this.ownedIds,
    required this.installedAt,
    this.sourceWords = const {},
    this.sourceAlternatives = const [],
    this.rollback,
  });

  final String id;
  final String name;
  final List<int> wordIds;
  final List<int> ownedIds;
  final DateTime installedAt;
  final Map<int, TableEntryData> sourceWords;
  final List<TableEntryData> sourceAlternatives;
  final DictionaryRollback? rollback;

  bool matchesSource(DictionarySource source) => id == source.id;

  InstalledDictionary withWords(List<int> ids, List<int> owned) =>
      InstalledDictionary(
        id: id,
        name: name,
        wordIds: ids,
        ownedIds: owned,
        installedAt: installedAt,
        sourceWords: {
          for (final id in ids)
            if (sourceWords[id] case final TableEntryData word) id: word,
        },
        sourceAlternatives: sourceAlternatives
            .where((row) => ids.contains(row.id))
            .toList(),
        rollback: rollback,
      );

  Map<String, dynamic> toJson({bool includeRollback = true}) => {
    'id': id,
    'name': name,
    'wordIds': wordIds,
    'ownedIds': ownedIds,
    'installedAt': installedAt.toIso8601String(),
    if (sourceWords.isNotEmpty)
      'sourceWords': sourceWords.values.map(encodeDictionaryWord).toList(),
    if (sourceAlternatives.isNotEmpty)
      'sourceAlternatives': sourceAlternatives
          .map(encodeDictionaryWord)
          .toList(),
    if (includeRollback && rollback != null) 'rollback': rollback!.toJson(),
  };

  factory InstalledDictionary.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String;
    final ids = (json['wordIds'] as List).cast<int>();
    return InstalledDictionary(
      id: json['id'] as String,
      name: name,
      wordIds: ids,
      ownedIds: (json['ownedIds'] as List).cast<int>(),
      installedAt: DateTime.parse(json['installedAt'] as String),
      sourceWords: {
        for (final value in json['sourceWords'] as List? ?? const [])
          if (decodeDictionaryWord(value as List) case final word
              when word.id != null)
            word.id!: word,
      },
      sourceAlternatives: [
        for (final value in json['sourceAlternatives'] as List? ?? const [])
          decodeDictionaryWord(value as List),
      ],
      rollback: json['rollback'] == null
          ? null
          : DictionaryRollback.fromJson(
              json['rollback'] as Map<String, dynamic>,
            ),
    );
  }
}

class DictionaryRollback {
  const DictionaryRollback(this.previous, this.changes);

  final InstalledDictionary previous;
  final List<DictionaryChange> changes;

  Map<String, dynamic> toJson() => {
    'previous': previous.toJson(includeRollback: false),
    'changes': changes.map((change) => change.toJson()).toList(),
  };

  factory DictionaryRollback.fromJson(Map<String, dynamic> json) =>
      DictionaryRollback(
        InstalledDictionary.fromJson(json['previous'] as Map<String, dynamic>),
        (json['changes'] as List)
            .map((row) => DictionaryChange.fromJson(row as List))
            .toList(),
      );
}
