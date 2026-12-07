import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_words.dart';
import '../models/keyboard_target.dart';
import '../providers/dictionary_providers.dart';
import 'dictionary_ui.dart';
import 'dictionary_update_sheet.dart';

class PreviewPage extends HookConsumerWidget {
  const PreviewPage({super.key, required this.preview});

  final ImportPreview preview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useState('');
    final target = useState(KeyboardTarget.android);
    final filter = useState(_PreviewFilter.all);
    final selection = useState<(bool, Set<WordKey>)>((true, const {}));
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final permission = ref.watch(imeStatusProvider).value == true;
    final existing = permission ? ref.watch(userWordsProvider).value : null;
    final groups = ref.watch(installedDictionariesProvider).value;
    final previous = groups
        ?.where(
          (group) =>
              (preview.sourceId != null && group.id == preview.sourceId) ||
              (preview.legacyCategory != null &&
                  group.id.startsWith('legacy:') &&
                  group.legacyCategory == preview.legacyCategory &&
                  group.name == preview.title),
        )
        .firstOrNull;
    final term = query.value.trim().toLowerCase();
    final visible = useMemoized(() {
      final matches = term.isEmpty
          ? preview.words
          : preview.words.where((word) => word.matches(term)).toList();
      return switch (filter.value) {
        _PreviewFilter.all => matches,
        _PreviewFilter.withCode =>
          matches.where((word) => word.shortcut != null).toList(),
        _PreviewFilter.mostFrequent => _mostFrequent(matches),
      };
    }, [preview, term, filter.value]);
    final known = useMemoized(
      () => {
        for (final word in existing ?? const <TableEntryData>[])
          word.normalized().key,
      },
      [existing],
    );
    bool contains(TableEntryData entry) =>
        selection.value.$1 != selection.value.$2.contains(entry.key);
    List<TableEntryData> chosen() =>
        preview.words.where(contains).toList(growable: false);
    final selectedCount = selection.value.$1
        ? preview.words.length - selection.value.$2.length
        : selection.value.$2.length;

    final canUpdate =
        preview.sourceId != null &&
        previous != null &&
        selectedCount == preview.words.length &&
        preview.failures.isEmpty &&
        !preview.isBackup;

    return DictionaryPage(
      title: preview.isBackup ? '恢复预览' : '词库预览',
      actions: [
        IconButton(
          tooltip: '导出选中词条',
          onPressed: selectedCount == 0 || busy
              ? null
              : () => exportWords(context, chosen()),
          icon: const Icon(Icons.ios_share_rounded),
        ),
      ],
      body: CustomScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.all(16),
            sliver: SliverList.list(
              children: [
                Card.filled(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    leading: const Icon(Icons.fact_check_outlined),
                    title: Text(
                      preview.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    subtitle: Text(
                      '${preview.words.length} 条有效词条'
                      '${preview.duplicateCount == 0 ? '' : ' · 已合并 ${preview.duplicateCount} 条重复'}'
                      '${preview.invalidCount == 0 ? '' : ' · 忽略 ${preview.invalidCount} 条空词'}',
                    ),
                  ),
                ),
                if (preview.isBackup) ...[
                  const SizedBox(height: 10),
                  Text(
                    '恢复以合并方式写入。备份包含 ${preview.groups.length} 个分组，已存在的词条会保留。',
                  ),
                ],
                if (previous != null)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('已安装 ${previous.wordIds.length} 条'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: ActionChip(
                    avatar: const Icon(Icons.keyboard_outlined, size: 17),
                    label: Text('目标键盘 · ${target.value.label}'),
                    onPressed: busy
                        ? null
                        : () async {
                            final chosen = await pickKeyboardTarget(context);
                            if (context.mounted && chosen != null) {
                              target.value = chosen;
                            }
                          },
                  ),
                ),
                if (preview.failures.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Card.filled(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: ExpansionTile(
                      title: Text('${preview.failures.length} 个文件无法导入'),
                      children: [
                        for (final failure in preview.failures)
                          ListTile(title: Text(failure)),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SearchBar(
                  hintText: '搜索词语或编码',
                  leading: const Icon(Icons.search_rounded),
                  onChanged: (value) => query.value = value,
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final option in _PreviewFilter.values)
                      ChoiceChip(
                        label: Text(option.label),
                        selected: filter.value == option,
                        onSelected: (_) => filter.value = option,
                      ),
                  ],
                ),
                Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text('已选择 $selectedCount 条'),
                    TextButton(
                      onPressed: () => selection.value = (true, const {}),
                      child: const Text('全选'),
                    ),
                    TextButton(
                      onPressed: () => selection.value = (false, const {}),
                      child: const Text('清空选择'),
                    ),
                    if (term.isNotEmpty || filter.value != _PreviewFilter.all)
                      TextButton(
                        onPressed: () => selection.value = (
                          false,
                          visible.map((word) => word.key).toSet(),
                        ),
                        child: const Text('只选筛选结果'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (visible.isEmpty)
            const SliverToBoxAdapter(
              child: PageNotice(
                icon: Icons.search_off_rounded,
                title: '没有匹配的词条',
              ),
            )
          else
            SliverList.builder(
              itemCount: visible.length,
              itemBuilder: (context, index) {
                final word = visible[index];
                return WordTile(
                  word: word,
                  selected: contains(word),
                  onTap: busy
                      ? null
                      : () {
                          final exceptions = {...selection.value.$2};
                          if (!exceptions.remove(word.key)) {
                            exceptions.add(word.key);
                          }
                          selection.value = (selection.value.$1, exceptions);
                        },
                );
              },
            ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: selectedCount == 0 || busy
                ? null
                : () => runAction(context, () async {
                    final words = chosen();
                    final destination = target.value;
                    if (destination != KeyboardTarget.android) {
                      await exportWords(context, words, target: destination);
                      return;
                    }
                    if (!await requireIme(context, ref) || !context.mounted) {
                      return;
                    }
                    if (canUpdate) {
                      final plan = await ref
                          .read(dictionaryTaskProvider.notifier)
                          .reviewUpdate(preview);
                      if (!context.mounted) return;
                      final remove = await showDictionaryUpdate(context, plan);
                      if (remove == null || !context.mounted) return;
                      await ref
                          .read(dictionaryTaskProvider.notifier)
                          .applyUpdate(preview, plan, removeObsolete: remove);
                      if (!context.mounted) return;
                      showMessage(
                        context,
                        '新增 ${plan.additions.length} 条，修改 ${plan.edits.length} 条，移除 ${remove ? plan.removals.length : 0} 条',
                      );
                      Navigator.of(context).pop();
                      return;
                    }
                    final existingCount = words
                        .where((word) => known.contains(word.key))
                        .length;
                    final ok = await confirmAction(
                      context,
                      preview.isBackup ? '确认恢复备份' : '确认写入系统词典',
                      '共选择 ${words.length} 条词条'
                      '${existing == null ? '' : '，其中 $existingCount 条已经存在'}。'
                      '支持系统词典的输入法可以读取写入结果。',
                    );
                    if (!ok || !context.mounted) return;
                    final result = await ref
                        .read(dictionaryTaskProvider.notifier)
                        .install(preview, words);
                    if (!context.mounted) return;
                    showMessage(
                      context,
                      '写入 ${result.inserted} 条，保留已有 ${result.existing} 条',
                    );
                    Navigator.of(context).pop();
                  }),
            icon: Icon(
              target.value == KeyboardTarget.android
                  ? Icons.system_update_alt_rounded
                  : Icons.file_download_outlined,
            ),
            label: Text(switch (target.value) {
              KeyboardTarget.gboard => '导出 Gboard ZIP',
              KeyboardTarget.rime => '导出 Rime 词表',
              KeyboardTarget.android when canUpdate => '查看更新差异',
              KeyboardTarget.android when preview.isBackup =>
                '恢复 $selectedCount 条',
              KeyboardTarget.android => '写入 $selectedCount 条',
            }),
          ),
        ),
      ),
    );
  }
}

enum _PreviewFilter {
  all('全部'),
  withCode('有编码'),
  mostFrequent('高频前 1000');

  const _PreviewFilter(this.label);

  final String label;
}

List<TableEntryData> _mostFrequent(List<TableEntryData> words) {
  final buckets = List.generate(256, (_) => <TableEntryData>[]);
  for (final word in words) {
    final bucket = buckets[word.frequency ?? 128];
    if (bucket.length < 1000) bucket.add(word);
  }
  return buckets.reversed.expand((bucket) => bucket).take(1000).toList();
}
