import 'dart:convert';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_change.dart';
import '../models/dictionary_words.dart';
import '../models/installed_dictionary.dart';
import 'system_dictionary.dart';

class DictionaryUpdatePlan {
  const DictionaryUpdatePlan(
    this.previous,
    this.additions,
    this.edits,
    this.removals,
    this.protectedCount,
  );

  final InstalledDictionary previous;
  final List<DictionaryChange> additions;
  final List<DictionaryChange> edits;
  final List<DictionaryChange> removals;
  final int protectedCount;

  Iterable<DictionaryChange> get codeChanges =>
      edits.where((change) => _codeChanged(change.before!, change.after!));
  Iterable<DictionaryChange> get frequencyChanges =>
      edits.where((change) => !_codeChanged(change.before!, change.after!));

  String get fingerprint => jsonEncode([
    previous.id,
    previous.installedAt.toIso8601String(),
    additions.map((change) => change.toJson()).toList(),
    edits.map((change) => change.toJson()).toList(),
    removals.map((change) => change.toJson()).toList(),
    protectedCount,
  ]);
}

class DictionaryUpdater {
  DictionaryUpdater(this.system);

  final SystemDictionary system;

  Future<DictionaryUpdatePlan> review(ImportPreview preview) async {
    final groups = await system.storage.read();
    return _plan(preview, groups, await system.words());
  }

  DictionaryUpdatePlan _plan(
    ImportPreview preview,
    List<InstalledDictionary> groups,
    List<TableEntryData> live,
  ) {
    final group = groups
        .where((item) => item.id == preview.sourceId)
        .firstOrNull;
    if (group == null) throw StateError('找不到这个词库的安装记录。');

    final liveById = {for (final row in live) row.id!: row};
    final liveByKey = {for (final row in live) row.normalized().key: row};
    final desired = {for (final word in preview.words) word.key: word};
    final blocked = <WordKey>{};
    final exclusive = group.ownedIds.toSet();
    for (final other in groups) {
      if (other.id != group.id) exclusive.removeAll(other.wordIds);
    }

    final edits = <DictionaryChange>[];
    final obsolete = <DictionaryChange>[];
    var protectedCount = 0;
    for (final id in group.wordIds) {
      final previous = liveById[id];
      final baseline = group.sourceWords[id];
      final known = baseline ?? previous?.normalized();
      if (known == null) continue;
      final next = desired[known.key];
      final canChange =
          baseline != null &&
          previous != null &&
          exclusive.contains(id) &&
          _sameWord(previous, baseline);
      if (!canChange) {
        if (previous == null || previous.normalized().key != known.key) {
          blocked.add(known.key);
        }
        if (next == null || previous == null || !_sameWord(previous, next)) {
          protectedCount++;
        }
      } else if (next == null) {
        obsolete.add(DictionaryChange(previous, null));
      } else {
        final weightChanged =
            baseline.originalWeight != null && next.originalWeight != null
            ? baseline.originalWeight != next.originalWeight
            : previous.normalized().frequency != next.frequency;
        if (weightChanged || _codeChanged(baseline, next)) {
          edits.add(
            DictionaryChange(
              dictionaryWordWithId(
                _replacement(previous, previous, source: baseline),
                id,
              ),
              _replacement(
                previous,
                next,
                frequency: weightChanged ? next.frequency : previous.frequency,
              ),
            ),
          );
        }
      }
    }

    final newWords = <WordKey, TableEntryData>{
      for (final word in preview.words)
        if (!blocked.contains(word.key) && !liveByKey.containsKey(word.key))
          word.key: word,
    };
    final oldByWord = <(String, String?), List<DictionaryChange>>{};
    for (final change in obsolete) {
      final before = change.before!.normalized();
      oldByWord.putIfAbsent((before.word, before.locale), () => []).add(change);
    }
    final newByWord = <(String, String?), List<TableEntryData>>{};
    for (final word in newWords.values) {
      newByWord.putIfAbsent((word.word, word.locale), () => []).add(word);
    }
    final renamed = <DictionaryChange>{};
    for (final candidate in oldByWord.entries) {
      final replacements = newByWord[candidate.key];
      if (candidate.value.length != 1 || replacements?.length != 1) continue;
      final old = candidate.value.single;
      final newWord = replacements!.single;
      edits.add(
        DictionaryChange(old.before, _replacement(old.before!, newWord)),
      );
      renamed.add(old);
      newWords.remove(newWord.key);
    }

    return DictionaryUpdatePlan(
      group,
      [for (final word in newWords.values) DictionaryChange(null, word)],
      edits,
      obsolete.where((change) => !renamed.contains(change)).toList(),
      protectedCount,
    );
  }

  Future<void> apply(
    ImportPreview preview,
    DictionaryUpdatePlan approved, {
    required bool removeObsolete,
    required void Function(int, int) progress,
  }) async {
    final groups = await system.storage.read();
    final live = await system.words();
    final plan = _plan(preview, groups, live);
    if (plan.fingerprint != approved.fingerprint) {
      throw StateError('词库在确认前发生变化，请重新预览差异。');
    }
    final changes = [
      ...plan.edits,
      if (removeObsolete) ...plan.removals,
      ...plan.additions,
    ];
    await _transaction(groups, changes, progress, (completed) {
      final previous = plan.previous;
      final liveById = {for (final word in live) word.id!: word};
      for (final change in completed) {
        if (change.before?.id case final int id) liveById.remove(id);
        if (change.after case final TableEntryData word) {
          liveById[word.id!] = word;
        }
      }
      final byKey = {
        for (final word in liveById.values) word.normalized().key: word,
      };
      final incomingKeys = {for (final word in preview.words) word.key};
      final members = previous.wordIds.where(liveById.containsKey).toSet();
      final owned = previous.ownedIds.where(liveById.containsKey).toSet();
      final baseline = {
        for (final entry in previous.sourceWords.entries)
          if (liveById.containsKey(entry.key)) entry.key: entry.value,
      };
      for (final word in preview.words) {
        if (byKey[word.key] case final TableEntryData actual) {
          final id = actual.id!;
          members.add(id);
          if (_sameWord(word, actual)) {
            final snapshot = baseline[id];
            if (snapshot == null ||
                (_sameWord(snapshot, word) &&
                    snapshot.originalCode == null &&
                    snapshot.originalWeight == null)) {
              baseline[id] = dictionaryWordWithId(word, id);
            }
          }
        }
      }
      for (final change in completed) {
        if (change.after case final TableEntryData row) {
          if (change.before == null) owned.add(row.id!);
          baseline[row.id!] = row.normalized();
        }
      }

      final membershipChanged =
          previous.id != preview.sourceId ||
          members.length != previous.wordIds.length ||
          !members.containsAll(previous.wordIds);
      final replacement = InstalledDictionary(
        id: preview.sourceId!,
        name: previous.name,
        wordIds: members.toList(),
        ownedIds: owned.toList(),
        sourceWords: baseline,
        sourceAlternatives: [
          for (final row in previous.sourceAlternatives)
            if (liveById.containsKey(row.id) && !incomingKeys.contains(row.key))
              row,
          ...preview.alternatives({
            for (final row in preview.words)
              if (byKey[row.key]?.id case final int id
                  when baseline.containsKey(id))
                row.key: id,
          }),
        ],
        installedAt: DateTime.now(),
        rollback: membershipChanged || completed.isNotEmpty
            ? DictionaryRollback(previous, completed)
            : previous.rollback,
      );
      return [
        for (final group in groups)
          if (group.id == previous.id) replacement else group,
      ];
    });
  }

  Future<void> undo(String id, void Function(int, int) progress) async {
    final groups = await system.storage.read();
    final group = groups.where((item) => item.id == id).firstOrNull;
    final undo = group?.rollback;
    if (group == null || undo == null) throw StateError('这个词库没有可回退的更新。');

    final live = await system.words();
    final byId = {for (final row in live) row.id!: row};
    final byKey = {for (final row in live) row.normalized().key: row};
    final owned = group.ownedIds.toSet();
    final shared = {
      for (final other in groups)
        if (other.id != id) ...other.wordIds,
    };
    for (final change in undo.changes) {
      if (change.after case final TableEntryData after) {
        final current = byId[after.id];
        if (current == null ||
            !_sameWord(current, after) ||
            shared.contains(after.id) ||
            !owned.contains(after.id)) {
          throw StateError('更新后的词条已被修改、删除或用于其他分组。为保留这些修改，本次无法回退。');
        }
      }
      if (change.before case final TableEntryData before) {
        final conflicting = byKey[before.normalized().key];
        if (conflicting != null && conflicting.id != change.after?.id) {
          throw StateError('系统词典已有与回退内容相同的词条。为保留现有词条，本次无法回退。');
        }
      }
    }

    final inverse = [
      for (final change in undo.changes.reversed)
        DictionaryChange(
          change.after == null ? null : byId[change.after!.id],
          change.before,
        ),
    ];
    await _transaction(groups, inverse, progress, (completed) {
      final restored = {
        for (final change in completed)
          if (change.before == null)
            change.after!.normalized().key: change.after!.id!,
      };
      final ids = <int, int>{
        for (final change in undo.changes)
          if (change.after == null)
            change.before!.id!: restored[change.before!.normalized().key]!,
      };
      final previous = undo.previous;
      final maintained = {...group.ownedIds, ...ids.keys};
      return [
        for (final item in groups)
          if (item.id == id)
            InstalledDictionary(
              id: previous.id,
              name: previous.name,
              wordIds: [
                for (final rowId in previous.wordIds)
                  if (ids.containsKey(rowId) || byId.containsKey(rowId))
                    ids[rowId] ?? rowId,
              ],
              ownedIds: [
                for (final rowId in previous.ownedIds)
                  if (maintained.contains(rowId)) ids[rowId] ?? rowId,
              ],
              sourceWords: {
                for (final entry in previous.sourceWords.entries)
                  if (ids.containsKey(entry.key) || byId.containsKey(entry.key))
                    ids[entry.key] ?? entry.key: dictionaryWordWithId(
                      entry.value,
                      ids[entry.key] ?? entry.key,
                    ),
              },
              sourceAlternatives: [
                for (final row in previous.sourceAlternatives)
                  if (ids.containsKey(row.id) || byId.containsKey(row.id))
                    dictionaryWordWithId(row, ids[row.id] ?? row.id!),
              ],
              installedAt: previous.installedAt,
            )
          else
            item,
      ];
    });
  }

  Future<void> _transaction(
    List<InstalledDictionary> groups,
    List<DictionaryChange> changes,
    void Function(int, int) progress,
    List<InstalledDictionary> Function(List<DictionaryChange>) records,
  ) async {
    final completed = <DictionaryChange>[];
    var saving = false;
    try {
      await _write(changes, completed, progress);
      final replacement = records(completed);
      saving = true;
      await system.storage.write(replacement);
    } on Object catch (error) {
      try {
        final live = completed.isEmpty
            ? const <int, TableEntryData>{}
            : {for (final row in await system.words()) row.id!: row};
        final inverse = <DictionaryChange>[];
        for (final change in completed.reversed) {
          final after = change.after;
          final current = live[after?.id];
          if (after != null &&
              (current == null || !_sameWord(current, after))) {
            throw StateError('写入后词条又发生变化，已保留这些修改。');
          }
          inverse.add(DictionaryChange(current, change.before));
        }
        final reversed = <DictionaryChange>[];
        await _write(inverse, reversed, (_, _) {});
        final restoredByKey = {
          for (final change in reversed)
            if (change.before == null)
              change.after!.normalized().key: change.after!.id!,
        };
        final remapped = {
          for (final change in completed)
            if (change.after == null)
              change.before!.id!:
                  restoredByKey[change.before!.normalized().key]!,
        };
        if (saving || remapped.isNotEmpty) {
          await system.storage.write([
            for (final group in groups)
              remapped.isEmpty ? group : _remapGroup(group, remapped),
          ]);
        }
      } on Object catch (rollbackError) {
        throw StateError('词库操作中断，撤销时也发生错误：$error / $rollbackError');
      }
      rethrow;
    }
  }

  Future<void> _write(
    List<DictionaryChange> changes,
    List<DictionaryChange> completed,
    void Function(int, int) progress,
  ) async {
    final insertions = <TableEntryData>[];
    for (final change in changes) {
      if (change.before case final TableEntryData before) {
        final updated = await system.api.changeWordIfUnchanged(
          before,
          change.after,
        );
        if (updated != 1) throw StateError('系统词条已变化，请重新预览。');
        final after = change.after;
        completed.add(
          DictionaryChange(
            before,
            after == null ? null : dictionaryWordWithId(after, before.id!),
          ),
        );
        progress(completed.length, changes.length);
      } else {
        insertions.add(change.after!);
      }
    }
    for (var start = 0; start < insertions.length; start += 300) {
      final batch = insertions.skip(start).take(300).toList();
      final ids = await system.api.addWords(batch);
      for (final (index, id) in ids.indexed) {
        completed.add(
          DictionaryChange(null, dictionaryWordWithId(batch[index], id)),
        );
      }
      if (ids.length != batch.length) throw StateError('系统只写入了部分词条。');
      progress(completed.length, changes.length);
    }
  }

  InstalledDictionary _remapGroup(
    InstalledDictionary group,
    Map<int, int> ids,
  ) {
    int remap(int id) => ids[id] ?? id;
    TableEntryData? remapWord(TableEntryData? word) =>
        word == null ? null : dictionaryWordWithId(word, remap(word.id!));
    final rollback = group.rollback;
    return InstalledDictionary(
      id: group.id,
      name: group.name,
      wordIds: group.wordIds.map(remap).toList(),
      ownedIds: group.ownedIds.map(remap).toList(),
      sourceWords: {
        for (final entry in group.sourceWords.entries)
          remap(entry.key): remapWord(entry.value)!,
      },
      sourceAlternatives: group.sourceAlternatives
          .map((row) => remapWord(row)!)
          .toList(),
      installedAt: group.installedAt,
      rollback: rollback == null
          ? null
          : DictionaryRollback(_remapGroup(rollback.previous, ids), [
              for (final change in rollback.changes)
                DictionaryChange(
                  remapWord(change.before),
                  remapWord(change.after),
                ),
            ]),
    );
  }
}

bool _sameWord(TableEntryData a, TableEntryData b) {
  final left = a.normalized();
  final right = b.normalized();
  return left.key == right.key && left.frequency == right.frequency;
}

bool _codeChanged(TableEntryData a, TableEntryData b) =>
    a.shortcut != b.shortcut ||
    (a.originalCode != null &&
        b.originalCode != null &&
        a.originalCode != b.originalCode);

TableEntryData _replacement(
  TableEntryData before,
  TableEntryData next, {
  TableEntryData? source,
  int? frequency,
}) => TableEntryData(
  id: before.id,
  word: next.word,
  shortcut: next.shortcut,
  locale: next.locale,
  frequency: frequency ?? next.frequency,
  appId: before.appId,
  originalCode: (source ?? next).originalCode,
  originalWeight: (source ?? next).originalWeight,
);
