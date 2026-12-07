import '../generated/dictionary_api.g.dart';

class DictionaryChange {
  const DictionaryChange(this.before, this.after);

  final TableEntryData? before;
  final TableEntryData? after;

  List<dynamic> toJson() => [
    if (before case final TableEntryData row)
      encodeDictionaryWord(row)
    else
      null,
    if (after case final TableEntryData row)
      encodeDictionaryWord(row)
    else
      null,
  ];

  factory DictionaryChange.fromJson(List<dynamic> value) => DictionaryChange(
    value.first == null ? null : decodeDictionaryWord(value.first as List),
    value.last == null ? null : decodeDictionaryWord(value.last as List),
  );
}

List<Object?> encodeDictionaryWord(TableEntryData word) => [
  word.id,
  word.word,
  word.frequency,
  word.locale,
  word.shortcut,
  word.appId,
  if (word.originalCode != null || word.originalWeight != null) ...[
    word.originalCode,
    word.originalWeight,
  ],
];

TableEntryData decodeDictionaryWord(List<dynamic> value) => TableEntryData(
  id: value[0] as int?,
  word: value[1] as String,
  frequency: value[2] as int?,
  locale: value[3] as String?,
  shortcut: value[4] as String?,
  appId: value[5] as int?,
  originalCode: value.length >= 8 ? value[6] as String? : null,
  originalWeight: value.length >= 8 ? value[7] as String? : null,
);

TableEntryData dictionaryWordWithId(TableEntryData row, int id) =>
    TableEntryData(
      id: id,
      word: row.word,
      frequency: row.frequency,
      locale: row.locale,
      shortcut: row.shortcut,
      appId: row.appId,
      originalCode: row.originalCode,
      originalWeight: row.originalWeight,
    );
