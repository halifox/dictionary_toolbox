import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dictionary_toolbox/generated/dictionary_api.g.dart';
import 'package:dictionary_toolbox/main.dart' as app;
import 'package:dictionary_toolbox/models/dictionary_source.dart';
import 'package:dictionary_toolbox/models/dictionary_words.dart';
import 'package:dictionary_toolbox/models/ime_format.dart';
import 'package:dictionary_toolbox/services/dictionary_catalog.dart';
import 'package:dictionary_toolbox/services/dictionary_exchange.dart';
import 'package:dictionary_toolbox/services/dictionary_files.dart';
import 'package:dictionary_toolbox/services/dictionary_storage.dart';
import 'package:dictionary_toolbox/services/system_dictionary.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late final catalog = DictionaryCatalog().load();

  testWidgets(
    'Android system dictionary inserts, reads, batches and uninstalls',
    (tester) async {
      app.main();
      await tester.pumpAndSettle();
      final api = DictionaryApi();
      final storage = DictionaryStorage();
      final system = SystemDictionary(api, storage);
      expect(
        await api.checkImeStatus(),
        isTrue,
        reason: 'Enable PureDict on the isolated emulator before running.',
      );
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final personal = TableEntryData(
        word: 'PureDict personal $stamp',
        locale: 'en_US',
      );
      final imported = TableEntryData(
        word: 'PureDict imported $stamp',
        shortcut: 'pdtest',
        locale: 'en_US',
        frequency: 32,
      );
      final packId = 'test:$stamp';
      try {
        await system.save(personal);
        final preview = ImportPreview(
          title: 'Android verification',
          sourceId: packId,
          entries: [personal, imported],
        );
        expect(
          (await system.install(preview, preview.words, (_, _) {})).inserted,
          1,
        );
        final live = (await system.words())
            .where((word) => word.word.endsWith('$stamp'))
            .toList();
        expect(
          live.map((word) => word.word),
          containsAll([personal.word, imported.word]),
        );
        expect(
          live.firstWhere((word) => word.word == imported.word).shortcut,
          'pdtest',
        );
        final exchange = DictionaryExchange();
        final groups = (await storage.read())
            .where((group) => group.id == packId)
            .toList();
        final backup = exchange.readBackup(
          utf8.decode(
            exchange.encode(live, ExportFormat.backup, groups: groups),
          ),
          'Android backup',
        );
        expect(await system.uninstall({packId}), 1);
        expect(
          (await system.install(backup, backup.words, (_, _) {})).inserted,
          1,
        );
        expect(
          await system.setLocale(
            live.where((word) => word.word == personal.word).toList(),
            'en_GB',
          ),
          1,
        );
        expect(await system.uninstall({packId}), 1);
        final remaining = (await system.words())
            .where((word) => word.word.endsWith('$stamp'))
            .single;
        expect(remaining.word, personal.word);
        expect(remaining.locale, 'en_GB');
        expect(
          DictionaryExchange().encode([remaining], ExportFormat.gboard),
          isNotEmpty,
        );
      } finally {
        final known = (await system.words()).where(
          (word) => word.word.endsWith('$stamp'),
        );
        await system.deleteWords(known.map((word) => word.id!).toSet());
        await system.uninstall({packId});
      }
    },
  );

  testWidgets('external dictionary downloads and parses on Android', (
    tester,
  ) async {
    final sources = await catalog;
    final remote = sources.firstWhere((source) => source.id == 'thuocl:car');
    final service = DictionaryFiles();
    final preview = await service.fetch(remote, (_, _) {}, refresh: true);
    expect(preview.sourceId, remote.id);
    expect(preview.words.length, greaterThan(1000));
    expect(preview.words.every((word) => word.locale == 'zh_CN'), isTrue);
  });

  testWidgets('cancels an HTTPS download before the handshake completes', (
    tester,
  ) async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final connection = Completer<void>();
    final sockets = <Socket>[];
    final listener = server.listen((socket) {
      sockets.add(socket);
      if (!connection.isCompleted) connection.complete();
    });
    final address = 'https://127.0.0.1:${server.port}/stall.dict.yaml';
    final files = DictionaryFiles();
    try {
      final download = files.fetch(
        DictionarySource(
          id: address,
          title: '取消下载验收',
          publisher: '测试',
          category: '测试',
          format: ImeFormat.rime,
          files: [address],
          homepage: address,
        ),
        (_, _) {},
      );
      final result = expectLater(
        download,
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            '下载已取消。',
          ),
        ),
      );
      await connection.future.timeout(const Duration(seconds: 5));
      files.cancelDownload();
      await result.timeout(const Duration(seconds: 3));
    } finally {
      files.cancelDownload();
      await listener.cancel();
      for (final socket in sockets) {
        socket.destroy();
      }
      await server.close();
    }
  });

  const expectedPyimCounts = {
    'art': 507,
    'culture': 35,
    'economy': 1066,
    'geology': 585,
    'history': 189,
    'life': 2473,
    'nature': 450,
    'people': 2071,
    'science': 400,
    'society': 9169,
    'sport': 95,
    'technology': 424,
  };
  for (final entry in expectedPyimCounts.entries) {
    testWidgets(
      '${entry.key} libpinyin table downloads, parses and imports in full',
      (tester) async {
        final source = (await catalog).singleWhere(
          (source) => source.id == 'pyim-legacy:${entry.key}',
        );
        expect(source.version, '2.8.1');
        final system = SystemDictionary(DictionaryApi(), DictionaryStorage());
        final beforeRows = await system.words();
        final before = beforeRows.map((word) => word.id!).toSet();
        final existing = {
          for (final word in beforeRows) word.normalized().key: word.frequency,
        };
        final imported = await DictionaryFiles().fetch(
          source,
          (_, _) {},
          refresh: true,
        );
        expect(imported.words, hasLength(entry.value));
        expect(imported.failures, isEmpty);
        expect(imported.sourceId, source.id);
        expect(
          imported.words.every(
            (word) => word.locale == 'zh_CN' && word.shortcut != null,
          ),
          isTrue,
        );

        final expected = {
          for (final word in imported.words) word.key: word.frequency,
        };
        final toInsert = {
          for (final entry in expected.entries)
            if (!existing.containsKey(entry.key)) entry.key: entry.value,
        };
        final packId =
            'verification:${source.id}:${DateTime.now().microsecondsSinceEpoch}';
        final preview = ImportPreview(
          title: source.title,
          sourceId: packId,
          entries: imported.words,
        );
        try {
          final result = await system.install(
            preview,
            preview.words,
            (_, _) {},
          );
          expect(result.inserted, toInsert.length);
          expect(result.existing, expected.length - toInsert.length);
          final after = await system.words();
          final actual = {
            for (final word in after)
              if (!before.contains(word.id))
                word.normalized().key: word.frequency,
          };
          expect(actual.length, toInsert.length);
          final differences = toInsert.entries
              .where((entry) => actual[entry.key] != entry.value)
              .length;
          expect(
            differences,
            0,
            reason: 'Imported words, shortcuts and frequencies must match.',
          );
          expect(
            {
              for (final word in after)
                if (before.contains(word.id))
                  word.normalized().key: word.frequency,
            },
            existing,
            reason: 'Existing words must keep their frequencies.',
          );
        } finally {
          await system.uninstall({packId});
        }
        expect((await system.words()).map((word) => word.id!).toSet(), before);
        debugPrint(
          'Verified ${source.category}: ${expected.length} words '
          '(${toInsert.length} inserted, ${expected.length - toInsert.length} retained)',
        );
      },
    );
  }
}
