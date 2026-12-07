import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_words.dart';
import '../models/ime_format.dart';
import '../parsers/text/rime_parser.dart';
import '../providers/dictionary_providers.dart';
import '../services/dictionary_drafts.dart';
import 'dictionary_ui.dart';
import 'preview_page.dart';

class DraftsPage extends ConsumerWidget {
  const DraftsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => DictionaryPage(
    title: '整理草稿',
    body: ref
        .watch(draftsProvider)
        .when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => PageNotice(
            icon: Icons.error_outline,
            title: '草稿无法读取',
            message: error.toString(),
          ),
          data: (drafts) => drafts.isEmpty
              ? const PageNotice(icon: Icons.edit_note, title: '还没有整理草稿')
              : ListView.builder(
                  itemCount: drafts.length,
                  itemBuilder: (context, index) {
                    final draft = drafts[index];
                    return ListTile(
                      title: Text(draft.title),
                      subtitle: Text('${draft.words.length} 条词条'),
                      onTap: () => openDraft(context, draft),
                      trailing: IconButton(
                        tooltip: '删除草稿',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => runAction(context, () async {
                          if (!await confirmAction(
                                context,
                                '删除草稿',
                                '删除「${draft.title}」？',
                              ) ||
                              !context.mounted) {
                            return;
                          }
                          await ref
                              .read(dictionaryDraftsProvider)
                              .remove(draft.id);
                          if (context.mounted) ref.invalidate(draftsProvider);
                        }),
                      ),
                    );
                  },
                ),
        ),
    bottom: Padding(
      padding: const EdgeInsets.all(16),
      child: FilledButton.icon(
        icon: const Icon(Icons.add),
        onPressed: () =>
            openDraft(context, DictionaryDraft.create('新词库草稿', [])),
        label: const Text('新建草稿'),
      ),
    ),
  );
}

Future<void> openDraft(BuildContext context, DictionaryDraft draft) =>
    Navigator.of(
      context,
    ).push<void>(MaterialPageRoute(builder: (_) => _DraftEditor(draft: draft)));

class _DraftEditor extends HookConsumerWidget {
  const _DraftEditor({required this.draft});
  final DictionaryDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = useTextEditingController(text: draft.title);
    final rows = useState(draft.words);
    final selected = useState(<WordKey>{});
    final query = useState('');
    final filter = useState(DraftFilter.all);
    final mergeSummary = useState<String?>(null);
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final saving = useState(false);
    final conflicts = useMemoized(() => filter.value.matches(rows.value), [
      rows.value,
      filter.value,
    ]);
    final visible = useMemoized(
      () => conflicts
          .where(
            (row) =>
                row.matches(query.value) ||
                (row.originalCode ?? '').toLowerCase().contains(query.value),
          )
          .toList(),
      [conflicts, query.value],
    );

    DictionaryDraft current(Iterable<TableEntryData> words) =>
        DictionaryDraft.create(
          title.text.trim().isEmpty ? draft.title : title.text.trim(),
          words,
          id: draft.id,
        );

    void replaceRows(Iterable<TableEntryData> words) {
      rows.value = current(words).words;
      selected.value = {};
    }

    Future<void> addFiles() => runAction(context, () async {
      final inputs = await pickDictionaryFiles();
      if (inputs.isEmpty || !context.mounted) return;
      final preview = await ref
          .read(dictionaryTaskProvider.notifier)
          .parse(inputs, ImeFormat.unknown);
      if (!context.mounted) return;
      final everything = [...rows.value, ...preview.sourceRows];
      replaceRows(everything);
      mergeSummary.value =
          '已合并 ${preview.sourceRows.length} 条，合并了 ${everything.length - rows.value.length} 条相同词条。'
          '${preview.failures.isEmpty ? '' : '\n${preview.failures.join('\n')}'}';
    });

    Future<void> editRow([TableEntryData? row]) async {
      final edited = await showDialog<TableEntryData>(
        context: context,
        builder: (_) => _EditDraftWord(row: row),
      );
      if (edited == null || !context.mounted) return;
      replaceRows([
        for (final word in rows.value)
          if (word == row) edited else word,
        if (row == null) edited,
      ]);
    }

    return DictionaryPage(
      title: '编辑草稿',
      actions: [
        IconButton(
          tooltip: '合并文件',
          onPressed: busy ? null : addFiles,
          icon: const Icon(Icons.library_add_outlined),
        ),
        IconButton(
          tooltip: '添加草稿词条',
          onPressed: busy ? null : editRow,
          icon: const Icon(Icons.add),
        ),
        IconButton(
          tooltip: '保存草稿',
          icon: const Icon(Icons.save_outlined),
          onPressed: saving.value
              ? null
              : () => runAction(context, () async {
                  saving.value = true;
                  try {
                    await ref
                        .read(dictionaryDraftsProvider)
                        .save(current(rows.value));
                    if (!context.mounted) return;
                    ref.invalidate(draftsProvider);
                    showMessage(context, '草稿已保存');
                  } finally {
                    if (context.mounted) saving.value = false;
                  }
                }),
        ),
      ],
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.list(
              children: [
                TextField(
                  controller: title,
                  decoration: const InputDecoration(labelText: '草稿名称'),
                ),
                const SizedBox(height: 12),
                SearchBar(
                  hintText: '搜索词语或编码',
                  onChanged: (value) =>
                      query.value = value.trim().toLowerCase(),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final mode in DraftFilter.values)
                      ChoiceChip(
                        label: Text(mode.label),
                        selected: filter.value == mode,
                        onSelected: (_) => filter.value = mode,
                      ),
                  ],
                ),
                if (mergeSummary.value case final String summary) Text(summary),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('${visible.length} 条 · 已选 ${selected.value.length} 条'),
                    TextButton(
                      onPressed: visible.isEmpty
                          ? null
                          : () => selected.value = {
                              for (final row in visible) row.originalKey,
                            },
                      child: const Text('选择本页'),
                    ),
                    if (selected.value.isNotEmpty) ...[
                      TextButton(
                        onPressed: () => selected.value = {},
                        child: const Text('取消选择'),
                      ),
                      TextButton(
                        child: const Text('批量编辑'),
                        onPressed: () async {
                          final edit = await showDialog<(String, String, int?)>(
                            context: context,
                            builder: (_) => const _BatchDraftEdit(),
                          );
                          if (edit == null || !context.mounted) return;
                          final (from, to, weight) = edit;
                          final result = <TableEntryData>[];
                          for (final row in rows.value) {
                            if (!selected.value.contains(row.originalKey)) {
                              result.add(row);
                              continue;
                            }
                            final code = row.originalCode ?? row.shortcut;
                            final next = from.isEmpty
                                ? code
                                : code?.replaceAll(from, to);
                            result.add(
                              TableEntryData(
                                word: row.word,
                                shortcut: next == null
                                    ? null
                                    : RimeParser.normalizeCode(next),
                                frequency: weight ?? row.frequency,
                                locale: row.locale,
                                originalCode: row.originalCode == null
                                    ? null
                                    : next,
                                originalWeight: weight == null
                                    ? row.originalWeight
                                    : weight.toString(),
                              ),
                            );
                          }
                          replaceRows(result);
                        },
                      ),
                      TextButton(
                        child: const Text('移除选中词条'),
                        onPressed: () async {
                          if (!await confirmAction(
                                context,
                                '移除草稿词条',
                                '移除选中的 ${selected.value.length} 条草稿词？',
                              ) ||
                              !context.mounted) {
                            return;
                          }
                          replaceRows(
                            rows.value.where(
                              (row) =>
                                  !selected.value.contains(row.originalKey),
                            ),
                          );
                        },
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          SliverList.builder(
            itemCount: visible.length,
            itemBuilder: (context, index) {
              final row = visible[index];
              return CheckboxListTile(
                value: selected.value.contains(row.originalKey),
                onChanged: (checked) {
                  final keys = {...selected.value};
                  if (checked == true) {
                    keys.add(row.originalKey);
                  } else {
                    keys.remove(row.originalKey);
                  }
                  selected.value = keys;
                },
                title: Text(row.word),
                subtitle: Text(
                  [
                    row.originalCode ?? row.shortcut ?? '无编码',
                    if (row.originalWeight ?? row.frequency?.toString()
                        case final String weight)
                      '词频 $weight',
                  ].join(' · '),
                ),
                secondary: IconButton(
                  tooltip: '编辑 ${row.word}',
                  onPressed: () => editRow(row),
                  icon: const Icon(Icons.edit_outlined),
                ),
              );
            },
          ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.icon(
          icon: const Icon(Icons.preview_outlined),
          onPressed: rows.value.isEmpty
              ? null
              : () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => PreviewPage(
                      preview: ImportPreview(
                        title: current(rows.value).title,
                        entries: rows.value,
                      ),
                    ),
                  ),
                ),
          label: const Text('预览并转换'),
        ),
      ),
    );
  }
}

class _EditDraftWord extends HookWidget {
  const _EditDraftWord({this.row});
  final TableEntryData? row;

  @override
  Widget build(BuildContext context) {
    final word = useTextEditingController(text: row?.word);
    final code = useTextEditingController(
      text: row?.originalCode ?? row?.shortcut,
    );
    final weight = useTextEditingController(
      text: row?.originalWeight ?? row?.frequency?.toString(),
    );
    return AlertDialog(
      title: const Text('编辑草稿词条'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: word,
              decoration: const InputDecoration(labelText: '词语'),
            ),
            TextField(
              controller: code,
              decoration: const InputDecoration(labelText: '编码'),
            ),
            TextField(
              controller: weight,
              decoration: const InputDecoration(labelText: '权重'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final text = word.text.trim();
            final inputCode = code.text.trim();
            final inputWeight = weight.text.trim();
            final number = double.tryParse(
              inputWeight.replaceFirst(RegExp(r'%$'), ''),
            );
            if (text.isEmpty ||
                (inputWeight.isNotEmpty &&
                    (number == null || !number.isFinite))) {
              return;
            }
            Navigator.pop(
              context,
              TableEntryData(
                word: text,
                shortcut: inputCode.isEmpty
                    ? null
                    : RimeParser.normalizeCode(inputCode),
                originalCode: inputCode.isEmpty ? null : inputCode,
                originalWeight: inputWeight.isEmpty ? null : inputWeight,
                frequency: number?.round(),
                locale: row?.locale ?? 'zh_CN',
              ),
            );
          },
          child: const Text('确定'),
        ),
      ],
    );
  }
}

class _BatchDraftEdit extends HookWidget {
  const _BatchDraftEdit();
  @override
  Widget build(BuildContext context) {
    final before = useTextEditingController();
    final after = useTextEditingController();
    final weight = useTextEditingController();
    return AlertDialog(
      title: const Text('批量编辑选中词条'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: before,
              decoration: const InputDecoration(labelText: '查找编码片段'),
            ),
            TextField(
              controller: after,
              decoration: const InputDecoration(labelText: '替换为'),
            ),
            TextField(
              controller: weight,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: '统一词频（可选）'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () {
            final value = int.tryParse(weight.text.trim());
            if (weight.text.trim().isNotEmpty &&
                (value == null || value < 1 || value > 255)) {
              return;
            }
            Navigator.pop(context, (before.text, after.text, value));
          },
          child: const Text('应用'),
        ),
      ],
    );
  }
}
