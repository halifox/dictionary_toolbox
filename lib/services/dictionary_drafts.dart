import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_change.dart';
import '../models/dictionary_words.dart';

class DictionaryDraft {
  const DictionaryDraft(this.id, this.title, this.updatedAt, this.words);

  final String id;
  final String title;
  final DateTime updatedAt;
  final List<TableEntryData> words;

  factory DictionaryDraft.fromJson(Map<String, dynamic> json) =>
      DictionaryDraft(
        json['id'] as String,
        json['title'] as String,
        DateTime.parse(json['updatedAt'] as String),
        (json['words'] as List)
            .map((row) => decodeDictionaryWord(row as List))
            .toList(),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'updatedAt': updatedAt.toIso8601String(),
    'words': words.map(encodeDictionaryWord).toList(),
  };

  static DictionaryDraft create(
    String title,
    Iterable<TableEntryData> words, {
    String? id,
  }) {
    final now = DateTime.now();
    return DictionaryDraft(
      id ?? now.microsecondsSinceEpoch.toString(),
      title,
      now,
      ImportPreview(title: title, entries: words).sourceRows,
    );
  }
}

class DictionaryDrafts {
  Future<Directory> _folder() async => Directory(
    path.join(
      (await getApplicationDocumentsDirectory()).path,
      'dictionary-drafts',
    ),
  );

  Future<List<DictionaryDraft>> list() async {
    final folder = await _folder();
    if (!await folder.exists()) return [];
    final drafts = <DictionaryDraft>[];
    await for (final file in folder.list(followLinks: false)) {
      if (file is File && file.path.endsWith('.json')) {
        drafts.add(
          DictionaryDraft.fromJson(
            jsonDecode(await file.readAsString()) as Map<String, dynamic>,
          ),
        );
      }
    }
    return drafts..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  Future<void> save(DictionaryDraft draft) async {
    final folder = await _folder();
    await folder.create(recursive: true);
    final file = File(path.join(folder.path, '${draft.id}.json'));
    final temporary = File('${file.path}.part');
    try {
      await temporary.writeAsString(jsonEncode(draft.toJson()), flush: true);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<void> remove(String id) async {
    final folder = await _folder();
    final file = File(path.join(folder.path, '$id.json'));
    if (await file.exists()) await file.delete();
  }
}

enum DraftFilter {
  all('全部'),
  sameWord('同词异码'),
  sameCode('同码异词');

  const DraftFilter(this.label);
  final String label;

  Object groupKey(TableEntryData row) => switch (this) {
    sameWord => (row.word, row.locale),
    sameCode => (row.originalCode ?? row.shortcut, row.locale),
    all => row.originalKey,
  };

  List<TableEntryData> matches(List<TableEntryData> rows) {
    if (this == all) return rows;
    final distinct = <Object, Set<String?>>{};
    for (final row in rows) {
      final code = row.originalCode ?? row.shortcut;
      if (this == sameCode && code == null) continue;
      distinct
          .putIfAbsent(groupKey(row), () => {})
          .add(this == sameWord ? code : row.word);
    }
    return rows
        .where((row) => (distinct[groupKey(row)]?.length ?? 0) > 1)
        .toList();
  }
}
