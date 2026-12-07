import '../generated/dictionary_api.g.dart';
import 'dictionary_change.dart';

class InstalledDictionary {
  InstalledDictionary({
    required this.id,
    required this.name,
    required this.wordIds,
    required this.ownedIds,
    required this.installedAt,
    this.legacyCategory,
    this.sourceWords = const {},
    this.rollback,
  });

  final String id;
  final String name;
  final List<int> wordIds;
  final List<int> ownedIds;
  final DateTime installedAt;
  final String? legacyCategory;
  final Map<int, TableEntryData> sourceWords;
  final DictionaryRollback? rollback;

  InstalledDictionary withWords(List<int> ids, List<int> owned) =>
      InstalledDictionary(
        id: id,
        name: name,
        wordIds: ids,
        ownedIds: owned,
        installedAt: installedAt,
        legacyCategory: legacyCategory,
        sourceWords: {
          for (final id in ids)
            if (sourceWords[id] case final TableEntryData word) id: word,
        },
        rollback: rollback,
      );

  Map<String, dynamic> toJson({bool includeRollback = true}) => {
    'id': id,
    'name': name,
    'wordIds': wordIds,
    'ownedIds': ownedIds,
    'installedAt': installedAt.toIso8601String(),
    if (legacyCategory != null) 'legacyCategory': legacyCategory,
    if (sourceWords.isNotEmpty)
      'sourceWords': sourceWords.values.map(encodeDictionaryWord).toList(),
    if (includeRollback && rollback != null) 'rollback': rollback!.toJson(),
  };

  factory InstalledDictionary.fromJson(Map<String, dynamic> json) {
    final name = json['name'] as String;
    final ids = (json['wordIds'] as List).cast<int>();
    final category =
        json['legacyCategory'] as String? ?? json['category'] as String?;
    return InstalledDictionary(
      id: json['id'] as String? ?? 'legacy:${json['source']}:$category:$name',
      name: name,
      wordIds: ids,
      ownedIds: (json['ownedIds'] as List?)?.cast<int>() ?? ids,
      installedAt: DateTime.parse(json['installedAt'] as String),
      legacyCategory: category,
      sourceWords: {
        for (final value in json['sourceWords'] as List? ?? const [])
          if (decodeDictionaryWord(value as List) case final word
              when word.id != null)
            word.id!: word,
      },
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
