import 'dart:convert';
import 'dart:io';

import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../services/delimited_dictionary.dart';
import '../services/dictionary_drafts.dart';
import '../services/dictionary_exchange.dart';
import '../services/dictionary_files.dart';
import 'dictionary_draft_page.dart';
import 'dictionary_ui.dart';

Future<void> openMappedTable(BuildContext context) => runAction(
  context,
  () async {
    final files = await pickDictionaryFiles();
    if (files.isEmpty || !context.mounted) return;
    if (files.length != 1) throw const FormatException('一次请选择一份 CSV 或 TSV 表格。');
    await _showMapper(context, files.single);
  },
);

Future<bool> tryMapTable(BuildContext context, List<ImportFile> files) async {
  if (files.length != 1) return false;
  final input = files.single;
  final name = input.name.toLowerCase();
  if (!name.endsWith('.csv') && !name.endsWith('.tsv')) return false;
  if (name.endsWith('.tsv')) {
    final marker = DictionaryExchange.tsvHeader;
    final bytes = await File(input.path)
        .openRead(0, marker.length)
        .expand((bytes) => bytes)
        .toList();
    if (String.fromCharCodes(bytes) == marker) return false;
  }
  if (context.mounted) await _showMapper(context, input);
  return true;
}

Future<void> _showMapper(BuildContext context, ImportFile input) async {
  final file = File(input.path);
  if (await file.length() > 64 * 1024 * 1024) {
    throw const FormatException('表格超过 64 MB。');
  }
  final text = await file.readAsString();
  if (LineSplitter.split(text).firstOrNull == '# PureDict TSV 1') {
    throw const FormatException('词库工具箱 4.x 无法导入 PureDict 的专用 TSV。');
  }
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => _MappedTablePage(name: input.name, text: text),
    ),
  );
}

class _MappedTablePage extends HookWidget {
  const _MappedTablePage({required this.name, required this.text});
  final String name;
  final String text;

  @override
  Widget build(BuildContext context) {
    final delimiter = useState(
      name.toLowerCase().endsWith('.tsv') ? '\t' : ',',
    );
    final header = useState(true);
    final chosen = useState<List<int?>>([0, 1, null, null]);
    final (table, error) = useMemoized<(DelimitedDictionary?, String?)>(() {
      try {
        final parsed = DelimitedDictionary(text, delimiter.value);
        return parsed.width == 0 ? (null, '表格没有可用的数据列。') : (parsed, null);
      } on FormatException catch (error) {
        return (null, error.message);
      }
    }, [text, delimiter.value]);
    final width = table?.width ?? 0;
    final columns = [
      for (final value in chosen.value)
        if (value != null && value < width) value else null,
    ];
    final firstRow = table?.cells.firstOrNull ?? [];
    return DictionaryPage(
      title: '映射表格列',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: ',', label: Text('逗号 CSV')),
              ButtonSegment(value: '\t', label: Text('制表符 TSV')),
              ButtonSegment(value: ';', label: Text('分号 CSV')),
            ],
            selected: {delimiter.value},
            onSelectionChanged: (selected) => delimiter.value = selected.single,
          ),
          SwitchListTile(
            title: const Text('首行是表头'),
            value: header.value,
            onChanged: (value) => header.value = value,
          ),
          if (error != null) Text(error),
          if (table != null) ...[
            for (final (index, name) in ['词语（必选）', '编码', '权重', '语言'].indexed)
              ListTile(
                title: Text(name),
                trailing: SizedBox(
                  width: MediaQuery.sizeOf(context).width * .48,
                  child: DropdownButton<int>(
                    isExpanded: true,
                    value: columns[index] ?? -1,
                    items: [
                      const DropdownMenuItem(value: -1, child: Text('未映射')),
                      for (var i = 0; i < width; i++)
                        DropdownMenuItem(
                          value: i,
                          child: Text(
                            header.value &&
                                    i < firstRow.length &&
                                    firstRow[i].toString().trim().isNotEmpty
                                ? '第 ${i + 1} 列 · ${firstRow[i]}'
                                : '第 ${i + 1} 列',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        chosen.value = [...columns]
                          ..[index] = value == -1 ? null : value,
                  ),
                ),
              ),
            for (final row in table.cells.skip(header.value ? 1 : 0).take(3))
              ListTile(
                title: Text(
                  row.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: table == null || columns.first == null
              ? null
              : () => runAction(context, () async {
                  final words = table.mapColumns(
                    hasHeader: header.value,
                    text: columns[0]!,
                    code: columns[1],
                    weight: columns[2],
                    locale: columns[3],
                  );
                  if (words.isEmpty) throw const FormatException('词语列没有可用的内容。');
                  await openDraft(context, DictionaryDraft.create(name, words));
                }),
          child: const Text('生成整理草稿'),
        ),
      ),
    );
  }
}
