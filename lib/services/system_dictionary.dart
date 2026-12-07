import '../generated/dictionary_api.g.dart';
import '../models/dictionary_change.dart';
import '../models/dictionary_words.dart';
import '../models/installed_dictionary.dart';
import 'dictionary_storage.dart';

class SystemDictionary {
  SystemDictionary(this.api, this.storage);

  final DictionaryApi api;
  final DictionaryStorage storage;

  Future<List<TableEntryData>> words() async {
    if (!await api.checkImeStatus()) {
      throw StateError('请先在 Android 输入法设置中启用词库工具箱。');
    }
    return api.queryWords();
  }

  Future<InstallResult> install(
    ImportPreview preview,
    List<TableEntryData> selection,
    void Function(int done, int total) progress,
  ) async {
    if (selection.isEmpty) return const InstallResult(0, 0);
    final records = await storage.read();
    final existing = {
      for (final word in await words())
        if (word.id != null) word.normalized().key: word.id!,
    };
    final unique = {
      for (final word in selection) word.normalized().key: word.normalized(),
    };
    final missing = unique.values
        .where((word) => !existing.containsKey(word.key))
        .toList();
    final inserted = <int>[];
    final insertedByKey = <WordKey, int>{};

    try {
      for (var offset = 0; offset < missing.length; offset += 300) {
        final batch = missing.skip(offset).take(300).toList(growable: false);
        final ids = await api.addWords(batch);
        inserted.addAll(ids);
        if (ids.length != batch.length) throw StateError('系统只写入了部分词条。');
        for (final (index, word) in batch.indexed) {
          insertedByKey[word.key] = ids[index];
        }
        progress(inserted.length, missing.length);
      }
      final allIds = {...existing, ...insertedByKey};
      final updated = [...records];
      final stamp = DateTime.now();
      final presentIds = existing.values.toSet();
      if (preview.isBackup) {
        final ownership = inserted.toSet();
        for (final group in preview.groups.entries) {
          final ids = {
            for (final key in group.value.words)
              if (unique.containsKey(key) && allIds[key] != null) allIds[key]!,
          };
          if (ids.isEmpty) continue;
          final previous = updated
              .where((item) => item.id == group.key)
              .firstOrNull;
          if (previous != null) updated.remove(previous);
          updated.add(
            InstalledDictionary(
              id: group.key,
              name: group.value.name,
              wordIds: {
                ...?previous?.wordIds.where(presentIds.contains),
                ...ids,
              }.toList(),
              ownedIds: {
                ...?previous?.ownedIds.where(presentIds.contains),
                for (final key in group.value.owned)
                  if (allIds[key] case final int id
                      when ids.contains(id) && ownership.remove(id))
                    id,
              }.toList(),
              installedAt: stamp,
              sourceWords: {
                ...?previous?.sourceWords,
                for (final key in group.value.words)
                  if (insertedByKey[key] case final int id
                      when ids.contains(id))
                    if (unique[key] case final TableEntryData row
                        when row.originalCode != null ||
                            row.originalWeight != null)
                      id: dictionaryWordWithId(row, id),
              },
              sourceAlternatives: [
                ...?previous?.sourceAlternatives,
                ...preview.alternatives({
                  for (final key in group.value.words)
                    if (insertedByKey[key] case final int id
                        when ids.contains(id))
                      key: id,
                }),
              ],
              rollback: previous?.rollback,
            ),
          );
        }
      } else {
        final previous = records
            .where((record) => record.id == preview.sourceId)
            .firstOrNull;
        if (previous != null) updated.remove(previous);
        updated.add(
          InstalledDictionary(
            id: preview.sourceId ?? 'file:${stamp.microsecondsSinceEpoch}',
            name: preview.title,
            wordIds: {
              ...?previous?.wordIds.where(presentIds.contains),
              for (final key in unique.keys) allIds[key]!,
            }.toList(),
            ownedIds: {
              ...?previous?.ownedIds.where(presentIds.contains),
              ...inserted,
            }.toList(),
            installedAt: stamp,
            sourceWords: {
              for (final entry
                  in previous?.sourceWords.entries ??
                      const <MapEntry<int, TableEntryData>>[])
                if (presentIds.contains(entry.key)) entry.key: entry.value,
              for (final entry in insertedByKey.entries)
                if (preview.sourceId != null ||
                    unique[entry.key]!.originalCode != null ||
                    unique[entry.key]!.originalWeight != null)
                  entry.value: dictionaryWordWithId(
                    unique[entry.key]!,
                    entry.value,
                  ),
            },
            sourceAlternatives: [
              ...?previous?.sourceAlternatives.where(
                (row) => presentIds.contains(row.id),
              ),
              ...preview.alternatives(insertedByKey),
            ],
            rollback: previous?.rollback,
          ),
        );
      }
      await storage.write(updated);
      return InstallResult(inserted.length, unique.length - inserted.length);
    } on Object catch (error) {
      try {
        await _remove(inserted);
      } on Object catch (rollbackError) {
        throw StateError('写入失败，撤销新增词条时也发生错误：$error / $rollbackError');
      }
      rethrow;
    }
  }

  Future<int> uninstall(Set<String> groupIds) async {
    await _checkPermission();
    final groups = await storage.read();
    final remaining = groups
        .where((group) => !groupIds.contains(group.id))
        .toList();
    final owned = {
      for (final group in groups)
        if (groupIds.contains(group.id)) ...group.ownedIds,
    };
    for (var index = 0; index < remaining.length && owned.isNotEmpty; index++) {
      final group = remaining[index];
      final retained = group.wordIds.where(owned.remove).toList();
      if (retained.isNotEmpty) {
        remaining[index] = group.withWords(
          group.wordIds,
          {...group.ownedIds, ...retained}.toList(),
        );
      }
    }
    final deleted = await _remove(owned.toList());
    await storage.write(remaining);
    return deleted;
  }

  Future<int> deleteWords(Set<int> ids) async {
    await _checkPermission();
    final deleted = await _remove(ids.toList());
    await _forget(ids, removeMembership: true);
    return deleted;
  }

  Future<void> save(TableEntryData word) async {
    await _checkPermission();
    final entry = word.normalized();
    if (entry.word.isEmpty) throw const FormatException('词条不能为空。');
    if (entry.id case final int id) {
      final updated = await api.modifyWord(id, entry);
      if (updated != 1) throw StateError('词条已被移除，请刷新列表。');
      await _forget({id});
    } else {
      if (await api.addWord(entry) < 0) throw StateError('Android 没有保存词条。');
    }
  }

  Future<int> setLocale(List<TableEntryData> selection, String? locale) async {
    await _checkPermission();
    final edited = <int>{};
    try {
      for (final word in selection) {
        final id = word.id;
        if (id == null) continue;
        final updated = await api.modifyWord(
          id,
          TableEntryData(
            word: word.word,
            shortcut: word.shortcut,
            frequency: word.frequency,
            locale: locale,
          ).normalized(),
        );
        if (updated == 1) edited.add(id);
      }
    } finally {
      await _forget(edited);
    }
    return edited.length;
  }

  Future<void> _checkPermission() async {
    if (!await api.checkImeStatus()) {
      throw StateError('请先在 Android 输入法设置中启用词库工具箱。');
    }
  }

  Future<int> _remove(List<int> ids) async {
    var count = 0;
    for (var start = 0; start < ids.length; start += 300) {
      count += await api.removeWords(ids.skip(start).take(300).toList());
    }
    return count;
  }

  Future<void> _forget(Set<int> ids, {bool removeMembership = false}) async {
    if (ids.isEmpty) return;
    final groups = await storage.read();
    await storage.write([
      for (final group in groups)
        group.withWords(
          removeMembership
              ? group.wordIds.where((id) => !ids.contains(id)).toList()
              : group.wordIds,
          group.ownedIds.where((id) => !ids.contains(id)).toList(),
        ),
    ]);
  }
}
