import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_words.dart';
import '../models/ime_format.dart';
import '../models/installed_dictionary.dart';
import '../providers/dictionary_providers.dart';
import 'catalog_page.dart';
import 'dictionary_ui.dart';
import 'import_page.dart';

class LibraryPage extends ConsumerWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(installedDictionariesProvider).value?.length;
    final enabled = ref.watch(imeStatusProvider).value == true;
    final busy = ref.watch(dictionaryTaskProvider) != null;
    return ListView(
      key: const PageStorageKey('library'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        const PageIntro(
          title: '我的词库',
          description: '编辑系统词条、管理已安装词库，并把个人词库备份到文件。',
          icon: Icons.bookmarks_rounded,
        ),
        const SizedBox(height: 16),
        _LibraryLink(
          icon: Icons.edit_note_rounded,
          title: '系统个人词典',
          description: '查看词条、快捷码和语言，支持批量操作',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const UserWordsPage()),
          ),
        ),
        _LibraryLink(
          icon: Icons.inventory_2_outlined,
          title: '已安装词库',
          description: count == null ? '查看系统中的导入分组' : '$count 个导入分组',
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const InstalledPacksPage()),
          ),
        ),
        _LibraryLink(
          icon: Icons.file_upload_outlined,
          title: '备份系统词典',
          description: '保留词条、快捷码、语言、词频和安装分组',
          onTap: busy
              ? null
              : () => runAction(context, () async {
                  if (!await requireIme(context, ref) || !context.mounted) {
                    return;
                  }
                  final words = await ref.read(userWordsProvider.future);
                  final groups = await ref.read(
                    installedDictionariesProvider.future,
                  );
                  if (!context.mounted) return;
                  await exportWords(
                    context,
                    words,
                    groups: groups,
                    backupOnly: true,
                  );
                }),
        ),
        _LibraryLink(
          icon: Icons.restore_rounded,
          title: '恢复备份',
          description: '选择 PureDict JSON 备份，预览后合并到系统词典',
          onTap: busy
              ? null
              : () => selectImportFiles(context, ref, ImeFormat.exchange),
        ),
        _LibraryLink(
          icon: Icons.keyboard_outlined,
          title: 'Android 输入法设置',
          description: enabled ? 'PureDict 已启用' : '启用 PureDict 后可读写系统词典',
          onTap: () => openImeSettings(context, ref),
        ),
        _LibraryLink(
          icon: Icons.cleaning_services_outlined,
          title: '清理下载缓存',
          description: '释放已下载外链文件占用的空间',
          onTap: busy
              ? null
              : () => runAction(context, () async {
                  await ref.read(dictionaryTaskProvider.notifier).clearCache();
                  if (context.mounted) showMessage(context, '已清理下载缓存');
                }),
        ),
      ],
    );
  }
}

class _LibraryLink extends StatelessWidget {
  const _LibraryLink({
    required this.icon,
    required this.title,
    required this.description,
    this.onTap,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Card.filled(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(description),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    ),
  );
}

class UserWordsPage extends HookConsumerWidget {
  const UserWordsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final query = useState('');
    final selection = useState<Set<int>>({});
    final permission = ref.watch(imeStatusProvider);
    final words = permission.value == true
        ? ref.watch(userWordsProvider)
        : null;
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final all = words?.value ?? const <TableEntryData>[];
    final term = query.value.trim().toLowerCase();
    final available = useMemoized(
      () =>
          term.isEmpty ? all : all.where((word) => word.matches(term)).toList(),
      [all, term],
    );
    final selected = all
        .where((word) => selection.value.contains(word.id))
        .toList();

    void toggle(int? id) {
      if (id == null) return;
      final updated = {...selection.value};
      if (!updated.remove(id)) updated.add(id);
      selection.value = updated;
    }

    Future<void> delete() => runAction(context, () async {
      if (!await confirmAction(
            context,
            '删除词条',
            '将从 Android 系统词典删除选中的 ${selected.length} 条词条。',
          ) ||
          !context.mounted) {
        return;
      }
      final count = await ref
          .read(dictionaryTaskProvider.notifier)
          .deleteWords(
            selected.map((word) => word.id).whereType<int>().toSet(),
          );
      if (!context.mounted) return;
      selection.value = {};
      showMessage(context, '已删除 $count 条词条');
    });

    final body = permission.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => PageNotice(
        icon: Icons.error_outline_rounded,
        title: '无法读取输入法状态',
        message: error.toString(),
      ),
      data: (enabled) {
        if (!enabled) {
          return PageNotice(
            icon: Icons.keyboard_outlined,
            title: '启用 PureDict 后可管理词条',
            message: '在 Android 设置里启用辅助输入法，日常输入仍可使用原来的键盘。',
            action: FilledButton(
              onPressed: () => openImeSettings(context, ref),
              child: const Text('打开设置'),
            ),
          );
        }
        return words!.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (error, _) => PageNotice(
            icon: Icons.error_outline_rounded,
            title: '无法读取系统词典',
            message: error.toString(),
            action: TextButton(
              onPressed: () => ref.invalidate(userWordsProvider),
              child: const Text('重试'),
            ),
          ),
          data: (_) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: SearchBar(
                  hintText: '搜索词语或快捷码',
                  leading: const Icon(Icons.search_rounded),
                  onChanged: (value) => query.value = value,
                ),
              ),
              if (selected.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('已选 ${selected.length} 条'),
                      TextButton(
                        onPressed: () => selection.value = available
                            .map((word) => word.id)
                            .whereType<int>()
                            .toSet(),
                        child: const Text('全选结果'),
                      ),
                      IconButton(
                        tooltip: '修改选中词条的语言',
                        icon: const Icon(Icons.translate_rounded),
                        onPressed: busy
                            ? null
                            : () => runAction(context, () async {
                                final value = await _pickLocale(context);
                                if (value == null || !context.mounted) return;
                                final count = await ref
                                    .read(dictionaryTaskProvider.notifier)
                                    .setLocale(
                                      selected,
                                      value.isEmpty ? null : value,
                                    );
                                if (context.mounted) {
                                  showMessage(context, '已修改 $count 条词条');
                                }
                              }),
                      ),
                      IconButton(
                        tooltip: '导出选中词条',
                        icon: const Icon(Icons.ios_share_rounded),
                        onPressed: busy
                            ? null
                            : () => exportWords(context, selected),
                      ),
                      IconButton(
                        tooltip: '删除选中词条',
                        icon: const Icon(Icons.delete_outline_rounded),
                        onPressed: busy ? null : delete,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: available.isEmpty
                    ? PageNotice(
                        icon: Icons.short_text_rounded,
                        title: term.isEmpty ? '系统词典还没有词条' : '没有匹配的词条',
                      )
                    : ListView.builder(
                        itemCount: available.length,
                        itemBuilder: (context, index) {
                          final word = available[index];
                          return WordTile(
                            word: word,
                            selected: selected.isEmpty
                                ? null
                                : selection.value.contains(word.id),
                            onLongPress: () => toggle(word.id),
                            onTap: selected.isNotEmpty
                                ? () => toggle(word.id)
                                : () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => EditWordPage(word: word),
                                    ),
                                  ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
    return DictionaryPage(
      title: '系统个人词典',
      body: body,
      actions: [
        if (selected.isNotEmpty)
          IconButton(
            tooltip: '取消选择',
            onPressed: () => selection.value = {},
            icon: const Icon(Icons.close_rounded),
          )
        else if (permission.value == true) ...[
          IconButton(
            tooltip: '选择全部搜索结果',
            onPressed: available.isEmpty
                ? null
                : () => selection.value = available
                      .map((word) => word.id)
                      .whereType<int>()
                      .toSet(),
            icon: const Icon(Icons.checklist_rounded),
          ),
          IconButton(
            tooltip: '新增词条',
            onPressed: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const EditWordPage(),
                    ),
                  ),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ],
    );
  }
}

class EditWordPage extends HookConsumerWidget {
  const EditWordPage({super.key, this.word});

  final TableEntryData? word;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = useTextEditingController(text: word?.word);
    final shortcut = useTextEditingController(text: word?.shortcut);
    final locale = useTextEditingController(text: word?.locale);
    final frequency = useState(
      (word?.frequency ?? 128).clamp(1, 255).toDouble(),
    );
    final busy = ref.watch(dictionaryTaskProvider) != null;
    return DictionaryPage(
      title: word == null ? '新增词条' : '编辑词条',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: text,
            decoration: const InputDecoration(labelText: '词语'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: shortcut,
            decoration: const InputDecoration(labelText: '快捷码（可选）'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: locale,
            decoration: InputDecoration(
              labelText: '语言代码（空白表示所有语言）',
              hintText: 'zh_CN',
              suffixIcon: IconButton(
                icon: const Icon(Icons.language_rounded),
                tooltip: '选择语言',
                onPressed: () async {
                  final value = await _pickLocale(context);
                  if (value != null && context.mounted) locale.text = value;
                },
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '词频 ${frequency.value.round()}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          Slider(
            value: frequency.value,
            min: 1,
            max: 255,
            divisions: 254,
            label: '${frequency.value.round()}',
            onChanged: (value) => frequency.value = value,
          ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.all(16),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: busy
                ? null
                : () => runAction(context, () async {
                    await ref
                        .read(dictionaryTaskProvider.notifier)
                        .saveWord(
                          TableEntryData(
                            id: word?.id,
                            word: text.text,
                            shortcut: shortcut.text,
                            locale: locale.text,
                            frequency: frequency.value.round(),
                          ),
                        );
                    if (context.mounted) Navigator.of(context).pop();
                  }),
            icon: const Icon(Icons.save_outlined),
            label: const Text('保存词条'),
          ),
        ),
      ),
    );
  }
}

Future<String?> _pickLocale(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final locale in ['', 'zh_CN', 'zh_TW', 'zh_HK', 'en_US'])
              ListTile(
                leading: const Icon(Icons.translate_rounded),
                title: Text(localeLabel(locale)),
                onTap: () => Navigator.pop(context, locale),
              ),
          ],
        ),
      ),
    );

class InstalledPacksPage extends HookConsumerWidget {
  const InstalledPacksPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final packs = ref.watch(installedDictionariesProvider);
    final groupSelection = useState<Set<String>>({});
    final busy = ref.watch(dictionaryTaskProvider) != null;

    void toggle(String id) {
      final updated = {...groupSelection.value};
      if (!updated.remove(id)) updated.add(id);
      groupSelection.value = updated;
    }

    return DictionaryPage(
      title: '已安装词库',
      actions: [
        if (groupSelection.value.isNotEmpty)
          IconButton(
            icon: const Icon(Icons.close_rounded),
            tooltip: '取消选择',
            onPressed: () => groupSelection.value = {},
          ),
        if (packs.value?.isNotEmpty ?? false)
          IconButton(
            icon: const Icon(Icons.checklist_rounded),
            tooltip: '全选分组',
            onPressed: () => groupSelection.value = packs.value!
                .map((pack) => pack.id)
                .toSet(),
          ),
      ],
      body: packs.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => PageNotice(
          icon: Icons.error_outline_rounded,
          title: '无法读取安装记录',
          message: error.toString(),
        ),
        data: (groups) => groups.isEmpty
            ? const PageNotice(
                icon: Icons.inventory_2_outlined,
                title: '还没有安装词库',
                message: '从词库中心下载，或选择本地词库文件。',
              )
            : ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: groups.length,
                itemBuilder: (context, index) {
                  final group = groups[groups.length - index - 1];
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card.filled(
                      child: ListTile(
                        leading: groupSelection.value.isEmpty
                            ? const Icon(Icons.inventory_2_outlined)
                            : Checkbox(
                                value: groupSelection.value.contains(group.id),
                                onChanged: (_) => toggle(group.id),
                              ),
                        title: Text(group.name),
                        subtitle: Text(
                          '${group.wordIds.length} 条 · ${MaterialLocalizations.of(context).formatShortDate(group.installedAt)}',
                        ),
                        trailing: const Icon(Icons.chevron_right_rounded),
                        onLongPress: () => toggle(group.id),
                        onTap: groupSelection.value.isNotEmpty
                            ? () => toggle(group.id)
                            : () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => InstalledPackPage(
                                    id: group.id,
                                    name: group.name,
                                  ),
                                ),
                              ),
                      ),
                    ),
                  );
                },
              ),
      ),
      bottom: groupSelection.value.isEmpty
          ? null
          : Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton.tonalIcon(
                icon: const Icon(Icons.delete_outline_rounded),
                label: Text('卸载 ${groupSelection.value.length} 个分组'),
                onPressed: busy
                    ? null
                    : () => _uninstall(context, ref, groupSelection.value, () {
                        groupSelection.value = {};
                      }),
              ),
            ),
    );
  }
}

class InstalledPackPage extends HookConsumerWidget {
  const InstalledPackPage({super.key, required this.id, required this.name});

  final String id;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = ref
        .watch(installedDictionariesProvider)
        .value
        ?.where((item) => item.id == id)
        .firstOrNull;
    final authorized = ref.watch(imeStatusProvider).value == true;
    final system = authorized ? ref.watch(userWordsProvider) : null;
    final query = useState('');
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final catalog = ref.watch(catalogProvider).value;
    final source = useMemoized(
      () => catalog
          ?.where(
            (source) =>
                source.id == id ||
                (id.startsWith('legacy:') &&
                    group?.legacyCategory == source.legacyCategory &&
                    group?.name == source.title),
          )
          .firstOrNull,
      [catalog, group, id],
    );
    final words = useMemoized(() {
      final ids = group?.wordIds.toSet() ?? <int>{};
      return system?.value?.where((word) => ids.contains(word.id)).toList() ??
          const <TableEntryData>[];
    }, [group, system?.value]);
    final term = query.value.trim().toLowerCase();
    final visible = term.isEmpty
        ? words
        : words.where((word) => word.matches(term)).toList();
    return DictionaryPage(
      title: name,
      actions: [
        if (source != null)
          IconButton(
            tooltip: '查看上游与更新',
            icon: const Icon(Icons.update_rounded),
            onPressed: busy
                ? null
                : () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => SourceDetailPage(source: source),
                    ),
                  ),
          ),
        if (group?.rollback != null)
          IconButton(
            tooltip: '回退最近一次更新',
            icon: const Icon(Icons.undo_rounded),
            onPressed: busy
                ? null
                : () => runAction(context, () async {
                    if (!await requireIme(context, ref) || !context.mounted) {
                      return;
                    }
                    if (!await confirmAction(
                          context,
                          '回退最近一次更新',
                          '恢复更新前的词库条目和编码。存在后续个人修改时会中止回退。',
                        ) ||
                        !context.mounted) {
                      return;
                    }
                    await ref
                        .read(dictionaryTaskProvider.notifier)
                        .undoUpdate(id);
                    if (!context.mounted) return;
                    showMessage(context, '已回退最近一次更新');
                    if (group!.rollback!.previous.id != id) {
                      Navigator.of(context).pop();
                    }
                  }),
          ),
        IconButton(
          tooltip: '导出此词库',
          onPressed: words.isEmpty || busy || group == null
              ? null
              : () => exportWords(
                  context,
                  words,
                  groups: <InstalledDictionary>[group],
                ),
          icon: const Icon(Icons.ios_share_rounded),
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SearchBar(
              hintText: '搜索此词库中的词语或编码',
              leading: const Icon(Icons.search_rounded),
              onChanged: (value) => query.value = value,
            ),
          ),
          Expanded(
            child: !authorized
                ? PageNotice(
                    icon: Icons.keyboard_outlined,
                    title: '启用 PureDict 后可以查看此词库',
                    action: TextButton(
                      onPressed: () => openImeSettings(context, ref),
                      child: const Text('打开设置'),
                    ),
                  )
                : system!.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (error, _) => PageNotice(
                      icon: Icons.error_outline_rounded,
                      title: '无法读取词条',
                      message: error.toString(),
                    ),
                    data: (_) => visible.isEmpty
                        ? const PageNotice(
                            icon: Icons.search_off_rounded,
                            title: '没有匹配的词条',
                          )
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (_, index) =>
                                WordTile(word: visible[index]),
                          ),
                  ),
          ),
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.tonalIcon(
          icon: const Icon(Icons.delete_outline_rounded),
          label: const Text('卸载此词库'),
          onPressed: busy || group == null
              ? null
              : () => _uninstall(context, ref, {id}, () {
                  Navigator.of(context).pop();
                }),
        ),
      ),
    );
  }
}

Future<void> _uninstall(
  BuildContext context,
  WidgetRef ref,
  Set<String> ids,
  VoidCallback onDone,
) => runAction(context, () async {
  if (!await requireIme(context, ref) || !context.mounted) return;
  if (!await confirmAction(
        context,
        '卸载选中的词库',
        '将删除这些分组独占的导入词条，并保留个人词条和其他分组共用的词条。',
      ) ||
      !context.mounted) {
    return;
  }
  final deleted = await ref
      .read(dictionaryTaskProvider.notifier)
      .uninstall(ids);
  if (!context.mounted) return;
  showMessage(context, '已卸载 ${ids.length} 个分组，移除 $deleted 条词条');
  onDone();
});
