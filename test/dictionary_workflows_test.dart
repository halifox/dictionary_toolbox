import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as path;
import 'package:dictionary_toolbox/generated/dictionary_api.g.dart';
import 'package:dictionary_toolbox/models/dictionary_change.dart';
import 'package:dictionary_toolbox/models/dictionary_words.dart';
import 'package:dictionary_toolbox/models/ime_format.dart';
import 'package:dictionary_toolbox/models/installed_dictionary.dart';
import 'package:dictionary_toolbox/models/online_library.dart';
import 'package:dictionary_toolbox/services/dictionary_exchange.dart';
import 'package:dictionary_toolbox/services/delimited_dictionary.dart';
import 'package:dictionary_toolbox/services/dictionary_files.dart';
import 'package:dictionary_toolbox/services/dictionary_storage.dart';
import 'package:dictionary_toolbox/services/dictionary_updates.dart';
import 'package:dictionary_toolbox/services/system_dictionary.dart';

void main() {
  late Directory scratch;
  setUp(
    () async => scratch = await Directory.systemTemp.createTemp(
      'dictionary-toolbox-test-',
    ),
  );
  tearDown(() => scratch.delete(recursive: true));

  test('multi-file Rime import resolves sub-tables and column order', () async {
    final root = await File(path.join(scratch.path, 'root.dict.yaml'))
        .writeAsString(
          '---\nname: root\nimport_tables: [child]\n...\n你好\tni hao\t12\n',
        );
    final child = await File(path.join(scratch.path, 'child.dict.yaml'))
        .writeAsString(
          '---\nname: child\ncolumns: [code, text, stem]\n...\nnǐ hǎo\t你好\tstem\n愛\t愛\tstem\n',
        );
    final preview = await DictionaryFiles().parse([
      ImportFile('root.dict.yaml', root.path),
      ImportFile('child.dict.yaml', child.path),
    ], ImeFormat.unknown);
    expect(preview.words.map((row) => row.word), ['你好', '愛']);
    expect(preview.words.first.shortcut, "ni'hao");
    expect(preview.duplicateCount, 1);
    expect(preview.failures, isEmpty);
  });

  test('backup, TSV, Gboard and Rime exports can be parsed again', () async {
    final word = TableEntryData(
      id: 1,
      word: '简体与繁體',
      locale: 'zh_TW',
      shortcut: 'jtf',
      frequency: 92,
    );
    final exchange = DictionaryExchange();
    for (final format in ExportFormat.values.where(
      (format) => format != ExportFormat.fcitx,
    )) {
      final filename = 'test.${format.extension}';
      final file = await File(path.join(scratch.path, filename))
          .writeAsBytes(exchange.encode([word], format));
      final preview = await DictionaryFiles().parse([
        ImportFile(filename, file.path),
      ], ImeFormat.unknown);
      final row = preview.words.single;
      expect(row.word, word.word, reason: format.label);
      expect(row.shortcut, word.shortcut, reason: format.label);
      if (format != ExportFormat.rime) {
        expect(row.locale, word.locale, reason: format.label);
      }
      if (format != ExportFormat.gboard) {
        expect(row.frequency, word.frequency, reason: format.label);
      }
    }
  });

  test(
    'Rime export preserves original codes, weights and collapsed tone variants',
    () async {
      final source = await File(path.join(scratch.path, 'tone.dict.yaml'))
          .writeAsString(
            '---\nname: tone\n...\n地名\tdì míng\t600\n地名\tdí míng\t42\n',
          );
      final preview = await DictionaryFiles().parse([
        ImportFile('tone.dict.yaml', source.path),
      ], ImeFormat.unknown);
      expect(preview.words, hasLength(1));
      expect(preview.sourceRows, hasLength(2));
      final exported = utf8.decode(
        DictionaryExchange().encode(
          preview.sourceRows,
          ExportFormat.rime,
          preserveOriginal: true,
        ),
      );
      expect(exported, contains('地名\tdì míng\t600'));
      expect(exported, contains('地名\tdí míng\t42'));

      final system = SystemDictionary(_MemoryApi(), _MemoryStore());
      await system.install(preview, preview.words, (_, _) {});
      final rows = originalRowsForExport(
        await system.words(),
        await system.storage.read(),
      );
      expect(
        rows.map((row) => row.originalCode),
        unorderedEquals(['dì míng', 'dí míng']),
      );
      final backup = utf8.decode(
        DictionaryExchange().encode(
          rows,
          ExportFormat.backup,
          groups: await system.storage.read(),
        ),
      );
      final restored = DictionaryExchange().readBackup(backup, '恢复');
      expect(
        restored.sourceRows.map((row) => row.originalWeight),
        unorderedEquals(['600', '42']),
      );
    },
  );

  test(
    'Rime UserDB reads active words and Fcitx5 ignores non-pinyin encodings',
    () async {
      final file = await File(path.join(scratch.path, 'test.userdb.txt'))
          .writeAsString(
            '# Rime user dictionary\n#@/db_name\ttest\n'
            'pin yin \t拼音\tc=24 d=1 t=12\n'
            'shan chu \t删除\tc=-1 d=0 t=12\n',
          );
      final preview = await DictionaryFiles().parse([
        ImportFile('test.userdb.txt', file.path),
      ], ImeFormat.unknown);
      final word = preview.words.single;
      expect(word.originalCode, 'pin yin');
      expect(word.originalWeight, '24');
      expect(
        utf8.decode(
          DictionaryExchange().encode(preview.words, ExportFormat.fcitx),
        ),
        "拼音 pin'yin 0\n",
      );
      expect(
        DictionaryExchange.fcitxCode(
          TableEntryData(word: '五笔', shortcut: 'ggll'),
        ),
        isNull,
      );
    },
  );

  test('CSV maps reordered columns and parses quoted delimiters', () {
    final source = DelimitedDictionary(
      'weight,code,word\r\n19,ni hao,"你好,世界"\r\n',
      ',',
    );
    final word = source
        .mapColumns(hasHeader: true, text: 2, code: 1, weight: 0)
        .single;
    expect(word.word, '你好,世界');
    expect(word.shortcut, "ni'hao");
    expect(word.originalWeight, '19');
  });

  test(
    'upstream weight checks ignore scaling changes and show actual raw changes',
    () async {
      final system = SystemDictionary(_MemoryApi(), _MemoryStore());
      final updater = DictionaryUpdater(system);
      ImportPreview pack(String rawWeight, int frequency) => _updatePack([
        TableEntryData(
          word: '地名',
          shortcut: "di'ming",
          originalCode: 'dì míng',
          originalWeight: rawWeight,
          frequency: frequency,
        ),
      ]);
      final initial = pack('90', 190);
      await system.install(initial, initial.words, (_, _) {});
      expect((await updater.review(pack('90', 121))).edits, isEmpty);
      final changed = await updater.review(pack('91', 190));
      expect(changed.frequencyChanges.single.before?.originalWeight, '90');
      expect(changed.frequencyChanges.single.after?.originalWeight, '91');
    },
  );

  test(
    'source-only backup keeps favorites and can be parsed without words',
    () async {
      final file = await File(path.join(scratch.path, 'sources.json'))
          .writeAsBytes(
            DictionaryExchange().encode(
              [],
              ExportFormat.backup,
              online: const OnlineLibrary(favorites: {'wanxiang:place-names'}),
            ),
          );
      final backup = await DictionaryFiles().parse([
        ImportFile('sources.json', file.path),
      ], ImeFormat.unknown);
      expect(backup.isBackup, isTrue);
      expect(backup.words, isEmpty);
      expect(backup.onlineBackup.favorites, {'wanxiang:place-names'});
    },
  );

  test(
    'reinstall is idempotent and shared and personal words survive uninstall',
    () async {
      final api = _MemoryApi();
      final store = _MemoryStore();
      final dictionary = SystemDictionary(api, store);
      final shared = TableEntryData(word: '共享词', shortcut: 'shared');
      final personal = TableEntryData(word: '个人常用词');
      await dictionary.save(personal);
      final packA = ImportPreview(
        title: 'A',
        sourceId: 'a',
        entries: [shared, personal],
      );
      final packB = ImportPreview(title: 'B', sourceId: 'b', entries: [shared]);
      expect(
        (await dictionary.install(packA, packA.words, (_, _) {})).inserted,
        1,
      );
      expect(
        (await dictionary.install(packA, packA.words, (_, _) {})).inserted,
        0,
      );
      expect(await store.read(), hasLength(1));
      await dictionary.install(packB, packB.words, (_, _) {});
      expect(await dictionary.uninstall({'a'}), 0);
      expect(await dictionary.uninstall({'b'}), 1);
      expect((await dictionary.words()).single.word, personal.word);
    },
  );

  test(
    'backup preserves ownership across restore and repeated restore',
    () async {
      final api = _MemoryApi();
      final store = _MemoryStore();
      final dictionary = SystemDictionary(api, store);
      await dictionary.save(TableEntryData(word: '个人词'));
      final pack = ImportPreview(
        title: '分组',
        sourceId: 'pack',
        entries: [
          TableEntryData(word: '个人词'),
          TableEntryData(word: '词库新词'),
        ],
      );
      await dictionary.install(pack, pack.words, (_, _) {});
      final exchange = DictionaryExchange();
      final bytes = exchange.encode(
        await dictionary.words(),
        ExportFormat.backup,
        groups: await store.read(),
      );
      final restore = exchange.readBackup(utf8.decode(bytes), '新设备恢复');
      final newDict = SystemDictionary(_MemoryApi(), _MemoryStore());
      expect(
        (await newDict.install(restore, restore.words, (_, _) {})).inserted,
        2,
      );
      expect(
        (await newDict.install(restore, restore.words, (_, _) {})).inserted,
        0,
      );
      expect(await newDict.storage.read(), hasLength(1));
      expect(await newDict.uninstall({'pack'}), 1);
      expect((await newDict.words()).single.word, '个人词');
    },
  );

  test('partial batch failure rolls back new rows', () async {
    final api = _MemoryApi()..failOnBatch = 2;
    final store = _MemoryStore();
    final dictionary = SystemDictionary(api, store);
    final preview = ImportPreview(
      title: '大批量',
      entries: [
        for (var index = 0; index < 301; index++)
          TableEntryData(word: '词$index'),
      ],
    );
    await expectLater(
      dictionary.install(preview, preview.words, (_, _) {}),
      throwsStateError,
    );
    expect(await dictionary.words(), isEmpty);
    expect(await store.read(), isEmpty);
  });

  test('diff and undo preserve shared and personally edited rows', () async {
    final api = _MemoryApi();
    final store = _MemoryStore();
    final system = SystemDictionary(api, store);
    final updater = DictionaryUpdater(system);
    final before = _updatePack([
      _row('改码', 'old'),
      _row('改频', 'freq', 12),
      _row('下架', 'gone'),
      _row('共享', 'shared'),
      _row('手改', 'personal', 20),
    ]);
    await system.install(before, before.words, (_, _) {});
    final shared = ImportPreview(
      title: '另一个词库',
      sourceId: 'shared',
      entries: [_row('共享', 'shared')],
    );
    await system.install(shared, shared.words, (_, _) {});
    final manual = api.rows.values.singleWhere((row) => row.word == '手改');
    await api.modifyWord(manual.id!, _row('手改', 'personal', 74));
    final after = _updatePack([
      _row('改码', 'new'),
      _row('改频', 'freq', 44),
      _row('手改', 'personal', 70),
      _row('新增', 'fresh'),
    ]);
    final plan = await updater.review(after);
    expect(plan.additions.single.after!.word, '新增');
    expect(plan.codeChanges.single.before!.word, '改码');
    expect(plan.frequencyChanges.single.after!.frequency, 44);
    expect(plan.removals.single.before!.word, '下架');
    expect(plan.protectedCount, 2);

    await updater.apply(after, plan, removeObsolete: true, progress: (_, _) {});
    expect(api.rows.values.map((row) => row.word), isNot(contains('下架')));
    expect(api.rows[manual.id!]!.frequency, 74);
    final persisted = (await store.read()).singleWhere(
      (group) => group.id == 'online',
    );
    expect(persisted.rollback!.changes, hasLength(4));
    await updater.undo('online', (_, _) {});
    expect(
      api.rows.values.map((row) => (row.word, row.shortcut, row.frequency)),
      unorderedEquals([
        ('改码', 'old', 128),
        ('改频', 'freq', 12),
        ('下架', 'gone', 128),
        ('共享', 'shared', 128),
        ('手改', 'personal', 74),
      ]),
    );
    expect((await store.read()).first.rollback, isNull);
  });

  test(
    'removals are optional, and undo refuses later personal edits',
    () async {
      final api = _MemoryApi();
      final system = SystemDictionary(api, _MemoryStore());
      final updater = DictionaryUpdater(system);
      final before = _updatePack([_row('更新', 'upt', 12), _row('保留', 'keep')]);
      await system.install(before, before.words, (_, _) {});
      final after = _updatePack([_row('更新', 'upt', 44)]);
      await updater.apply(
        after,
        await updater.review(after),
        removeObsolete: false,
        progress: (_, _) {},
      );
      expect(api.rows.values.map((row) => row.word), contains('保留'));
      final edited = api.rows.values.singleWhere((row) => row.word == '更新');
      await system.save(
        dictionaryWordWithId(_row('更新', 'upt', 90), edited.id!),
      );
      await expectLater(updater.undo('online', (_, _) {}), throwsStateError);
      expect(api.rows[edited.id!]!.frequency, 90);
    },
  );

  test(
    'older installs without a source snapshot preserve unproven rows',
    () async {
      final api = _MemoryApi();
      final store = _MemoryStore();
      final system = SystemDictionary(api, store);
      final updater = DictionaryUpdater(system);
      final old = await api.addWord(_row('旧词', 'old', 12));
      final unchanged = await api.addWord(_row('比对成功', 'same', 15));
      await store.write([
        InstalledDictionary(
          id: 'online',
          name: '在线词库',
          wordIds: [old, unchanged],
          ownedIds: [old, unchanged],
          installedAt: DateTime(2026),
        ),
      ]);
      final after = _updatePack([_row('比对成功', 'same', 15), _row('加词', 'add')]);
      final plan = await updater.review(after);
      expect(plan.protectedCount, 1);
      expect(plan.removals, isEmpty);
      await updater.apply(
        after,
        plan,
        removeObsolete: true,
        progress: (_, _) {},
      );
      expect(api.rows[old]!.word, '旧词');
      expect((await store.read()).single.sourceWords.keys, contains(unchanged));
    },
  );

  test(
    'failed differential insert restores previous edits and row references',
    () async {
      final api = _MemoryApi()..failOnBatch = 2;
      final store = _MemoryStore();
      final system = SystemDictionary(api, store);
      final updater = DictionaryUpdater(system);
      final before = _updatePack([_row('改频', 'freq', 12), _row('下架', 'gone')]);
      await system.install(before, before.words, (_, _) {});
      final after = _updatePack([_row('改频', 'freq', 44), _row('加词', 'add')]);
      await expectLater(
        updater.apply(
          after,
          await updater.review(after),
          removeObsolete: true,
          progress: (_, _) {},
        ),
        throwsStateError,
      );
      expect(
        api.rows.values.map((row) => (row.word, row.frequency)),
        unorderedEquals([('改频', 12), ('下架', 128)]),
      );
      final group = (await store.read()).single;
      expect(group.wordIds, unorderedEquals(api.rows.keys));
      expect(group.sourceWords.keys, unorderedEquals(api.rows.keys));
      expect(group.rollback, isNull);
    },
  );

  test(
    'failed update bookkeeping reverts the dictionary and stored state',
    () async {
      final api = _MemoryApi();
      final store = _MemoryStore();
      final system = SystemDictionary(api, store);
      final updater = DictionaryUpdater(system);
      final before = _updatePack([_row('原词', 'first', 12)]);
      await system.install(before, before.words, (_, _) {});
      final after = _updatePack([_row('原词', 'first', 44), _row('加词', 'add')]);
      store.failNextWrite = true;
      await expectLater(
        updater.apply(
          after,
          await updater.review(after),
          removeObsolete: false,
          progress: (_, _) {},
        ),
        throwsStateError,
      );
      expect(api.rows.values.single.frequency, 12);
      expect((await store.read()).single.rollback, isNull);
    },
  );

  test('4.x import rejects PureDict backups and TSV exports', () async {
    final backup = await File(path.join(scratch.path, 'puredict.json'))
        .writeAsString(
          jsonEncode({
            'format': 'puredict-backup',
            'version': 1,
            'words': [
              {'word': '旧词条'},
            ],
          }),
        );
    final tsv = await File(path.join(scratch.path, 'puredict.tsv'))
        .writeAsString(
          '# PureDict TSV 1\nword\tshortcut\tlocale\tfrequency\n旧词条\tjiu\tzh_CN\t10\n',
        );
    for (final file in [backup, tsv]) {
      await expectLater(
        DictionaryFiles().parse([
          ImportFile(path.basename(file.path), file.path),
        ], ImeFormat.unknown),
        throwsFormatException,
      );
    }
  });

  final samples = Platform.environment['PUREDICT_UPSTREAM_SAMPLES'];
  if (samples != null) {
    test(
      'downloaded upstream files are parsed by the production import pipeline',
      () async {
        for (final file in Directory(samples).listSync().whereType<File>()) {
          final name = path.basename(file.path);
          final format = name.startsWith('THUOCL_')
              ? ImeFormat.wordFrequency
              : ImeFormat.unknown;
          final result = await DictionaryFiles().parse([
            ImportFile(name, file.path),
          ], format);
          expect(result.words, isNotEmpty, reason: name);
          expect(
            result.words.every(
              (row) => row.frequency! >= 1 && row.frequency! <= 255,
            ),
            isTrue,
            reason: name,
          );
          stdout.writeln('$name: ${result.words.length} parsed entries');
        }
      },
    );
  }
}

ImportPreview _updatePack(List<TableEntryData> entries) =>
    ImportPreview(title: '在线词库', sourceId: 'online', entries: entries);

TableEntryData _row(String word, String code, [int frequency = 128]) =>
    TableEntryData(word: word, shortcut: code, frequency: frequency);

class _MemoryStore extends DictionaryStorage {
  List<InstalledDictionary> value = [];
  bool failNextWrite = false;

  @override
  Future<List<InstalledDictionary>> read() async => [...value];

  @override
  Future<void> write(List<InstalledDictionary> dictionaries) async {
    value = [
      for (final group in dictionaries)
        InstalledDictionary.fromJson(
          jsonDecode(jsonEncode(group.toJson())) as Map<String, dynamic>,
        ),
    ];
    if (failNextWrite) {
      failNextWrite = false;
      throw StateError('模拟安装记录保存失败');
    }
  }
}

class _MemoryApi extends DictionaryApi {
  final rows = <int, TableEntryData>{};
  int nextId = 1;
  int batches = 0;
  int? failOnBatch;

  @override
  Future<bool> checkImeStatus() async => true;

  @override
  Future<List<TableEntryData>> queryWords() async => rows.values.toList();

  @override
  Future<int> modifyWord(int id, TableEntryData word) async {
    if (!rows.containsKey(id)) return 0;
    rows[id] = dictionaryWordWithId(word, id);
    return 1;
  }

  @override
  Future<int> changeWordIfUnchanged(
    TableEntryData previous,
    TableEntryData? replacement,
  ) async {
    final live = rows[previous.id];
    if (live == null ||
        live.key != previous.key ||
        live.frequency != previous.frequency ||
        live.appId != previous.appId) {
      return 0;
    }
    final id = previous.id!;
    if (replacement == null) {
      rows.remove(id);
      return 1;
    }
    return modifyWord(id, replacement);
  }

  @override
  Future<int> addWord(TableEntryData word) async {
    final id = nextId++;
    rows[id] = TableEntryData(
      id: id,
      word: word.word,
      shortcut: word.shortcut,
      locale: word.locale,
      frequency: word.frequency,
      appId: word.appId ?? 0,
    );
    return id;
  }

  @override
  Future<List<int>> addWords(List<TableEntryData> words) async {
    if (++batches == failOnBatch) throw StateError('模拟系统写入失败');
    return [for (final word in words) await addWord(word)];
  }

  @override
  Future<int> removeWords(List<int> ids) async =>
      ids.where((id) => rows.remove(id) != null).length;
}
