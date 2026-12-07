import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:dictionary_toolbox/features/library_page.dart';
import 'package:dictionary_toolbox/features/preview_page.dart';
import 'package:dictionary_toolbox/generated/dictionary_api.g.dart';
import 'package:dictionary_toolbox/models/dictionary_words.dart';
import 'package:dictionary_toolbox/services/dictionary_storage.dart';
import 'package:dictionary_toolbox/services/system_dictionary.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('diff confirmation and rollback change the Android dictionary', (
    tester,
  ) async {
    final api = DictionaryApi();
    final system = SystemDictionary(api, DictionaryStorage());
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final packId = 'update-verification:$stamp';
    const name = '更新验收词库';
    TableEntryData term(String name, String code, [int frequency = 128]) =>
        TableEntryData(
          word: '验收$name $stamp',
          shortcut: code,
          frequency: frequency,
        );
    ImportPreview version(List<TableEntryData> rows) =>
        ImportPreview(title: name, sourceId: packId, entries: rows);
    Future<List<TableEntryData>> readWords() async => (await system.words())
        .where((row) => row.word.endsWith(' $stamp'))
        .toList();

    final renamed = term('改码', 'old');
    final weighted = term('改频', 'freq', 12);
    final obsolete = term('移除', 'gone');
    final personal = term('编辑', 'edit');
    final addition = term('新增', 'add');
    final before = version([renamed, weighted, obsolete, personal]);
    final after = version([
      term('改码', 'new'),
      term('改频', 'freq', 44),
      addition,
    ]);
    try {
      await system.install(before, before.words, (_, _) {});
      final oldPerson = (await readWords()).singleWhere(
        (row) => row.word == personal.word,
      );
      final updatedPerson = TableEntryData(
        id: oldPerson.id,
        word: oldPerson.word,
        shortcut: 'mine',
        frequency: 81,
      );
      expect(await api.modifyWord(oldPerson.id!, updatedPerson), 1);
      expect(await api.changeWordIfUnchanged(oldPerson, null), 0);
      expect(
        (await readWords())
            .singleWhere((row) => row.id == oldPerson.id)
            .shortcut,
        'mine',
      );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Column(
                  children: [
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) => PreviewPage(preview: after),
                        ),
                      ),
                      child: const Text('打开上游词库'),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).push<void>(
                        MaterialPageRoute(
                          builder: (_) =>
                              InstalledPackPage(id: packId, name: name),
                        ),
                      ),
                      child: const Text('打开已安装词库'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await _tap(tester, find.text('打开上游词库'));
      await _tap(tester, find.text('查看更新差异'));
      for (final title in [
        '新增词条 · 1',
        '编码变化 · 1',
        '词频变化 · 1',
        '上游移除 · 1',
        '保留 1 条词条',
      ]) {
        expect(find.text(title), findsOneWidget);
      }
      final remove = find.widgetWithText(SwitchListTile, '同步移除上游已删除的词条');
      await tester.ensureVisible(remove);
      expect(tester.widget<SwitchListTile>(remove).value, isFalse);
      await _tap(tester, remove);
      await _tap(tester, find.text('确认更新'));
      await _waitFor(tester, find.text('打开已安装词库'));
      expect(
        (await readWords()).map(
          (row) => (row.word, row.shortcut, row.frequency),
        ),
        unorderedEquals([
          (renamed.word, 'new', 128),
          (weighted.word, 'freq', 44),
          (personal.word, 'mine', 81),
          (addition.word, 'add', 128),
        ]),
      );

      await _tap(tester, find.text('打开已安装词库'));
      await _tap(tester, find.byTooltip('回退最近一次更新'));
      await _tap(tester, find.text('确认'));
      await _waitFor(tester, find.text('已回退最近一次更新'));
      expect(
        (await readWords()).map(
          (row) => (row.word, row.shortcut, row.frequency),
        ),
        unorderedEquals([
          (renamed.word, 'old', 128),
          (weighted.word, 'freq', 12),
          (personal.word, 'mine', 81),
          (obsolete.word, 'gone', 128),
        ]),
      );
      expect(find.byTooltip('回退最近一次更新'), findsNothing);
    } finally {
      await system.uninstall({packId});
      await system.deleteWords(
        (await readWords()).map((row) => row.id!).toSet(),
      );
    }
  });
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var step = 0; step < 50 && finder.evaluate().isEmpty; step++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(finder, findsOneWidget);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await _waitFor(tester, finder);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
