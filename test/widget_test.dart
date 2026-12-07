import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dictionary_toolbox/features/mapped_table_page.dart';
import 'package:dictionary_toolbox/features/preview_page.dart';
import 'package:dictionary_toolbox/generated/dictionary_api.g.dart';
import 'package:dictionary_toolbox/main.dart';
import 'package:dictionary_toolbox/models/dictionary_source.dart';
import 'package:dictionary_toolbox/models/dictionary_words.dart';
import 'package:dictionary_toolbox/models/ime_format.dart';
import 'package:dictionary_toolbox/providers/dictionary_providers.dart';
import 'package:dictionary_toolbox/services/dictionary_files.dart';

void main() {
  testWidgets('automatic table mapping rejects the PureDict TSV header', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('导入转换'))),
    );
    final context = tester.element(find.text('导入转换'));
    await tester.runAsync(() async {
      final directory = await Directory.systemTemp.createTemp('toolbox-tsv-');
      try {
        final file = await File('${directory.path}/legacy.tsv').writeAsString(
          '# PureDict TSV 1\r\nword\tshortcut\tlocale\tfrequency\r\n词条\tci\tzh_CN\t42\r\n',
        );
        await expectLater(
          tryMapTable(context, [
            ImportFile('legacy.tsv', file.path),
          ]).timeout(const Duration(seconds: 2)),
          throwsFormatException,
        );
      } finally {
        await directory.delete(recursive: true);
      }
    });
    expect(find.text('映射表格列'), findsNothing);
  });

  testWidgets('catalog, conversion and library work on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          catalogProvider.overrideWith(
            (ref) async => [
              const DictionarySource(
                id: 'test:pack',
                title: '测试成语词库',
                publisher: '测试来源',
                category: '成语',
                format: ImeFormat.wordFrequency,
                files: ['https://example.test/sample.txt'],
                homepage: 'https://example.test',
              ),
            ],
          ),
          installedDictionariesProvider.overrideWith((ref) async => []),
          imeStatusProvider.overrideWith((ref) async => false),
        ],
        child: const MyApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('发现词库'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), '找不到');
    await tester.pumpAndSettle();
    expect(find.text('没有符合条件的词库'), findsOneWidget);

    await tester.tap(find.text('导入转换'));
    await tester.pumpAndSettle();
    expect(find.text('选择词库文件'), findsOneWidget);
    await tester.tap(find.text('文件格式'));
    await tester.pumpAndSettle();
    expect(find.text('搜索格式或扩展名'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.tap(find.text('我的词库').last);
    await tester.pumpAndSettle();
    expect(find.text('系统个人词典'), findsOneWidget);
    await tester.tap(find.text('系统个人词典'));
    await tester.pumpAndSettle();
    expect(find.text('启用词库工具箱 后可管理词条'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filtered preview keeps word rows visible on a 320dp screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          installedDictionariesProvider.overrideWith((ref) async => []),
          imeStatusProvider.overrideWith((ref) async => false),
        ],
        child: MaterialApp(
          home: PreviewPage(
            preview: ImportPreview(
              title: '测试拼音词库',
              entries: [
                TableEntryData(word: '示例一', frequency: 1, shortcut: 'shi'),
                TableEntryData(word: '示例二', frequency: 30, shortcut: 'shi'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('高频前 1000'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('只选筛选结果'));
    await tester.pumpAndSettle();
    expect(find.text('示例二').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('preview chooses an action for each target keyboard', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dictionaryApiProvider.overrideWithValue(_DisabledImeApi()),
          installedDictionariesProvider.overrideWith((ref) async => []),
          imeStatusProvider.overrideWith((ref) async => false),
        ],
        child: MaterialApp(
          home: PreviewPage(
            preview: ImportPreview(
              title: '示例词库',
              entries: [
                TableEntryData(word: '示例', frequency: 72, shortcut: 'shi'),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('写入 1 条'), findsOneWidget);
    var current = 'Android 系统词典';
    for (final (target, action) in [
      ('Gboard', '导出 Gboard ZIP'),
      ('Rime', '导出 Rime 词表'),
      ('Android 系统词典', '写入 1 条'),
    ]) {
      await tester.tap(find.text('目标键盘 · $current'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(target));
      await tester.pumpAndSettle();
      expect(find.text(action), findsOneWidget);
      current = target;
    }
    await tester.tap(find.text('写入 1 条'));
    await tester.pumpAndSettle();
    expect(find.text('启用词库工具箱'), findsOneWidget);
  });
}

class _DisabledImeApi extends DictionaryApi {
  @override
  Future<bool> checkImeStatus() async => false;
}
