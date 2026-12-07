import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/dictionary_api.g.dart';
import '../models/installed_dictionary.dart';
import '../models/online_library.dart';
import '../providers/dictionary_providers.dart';
import 'dictionary_ui.dart';

Future<void> backupDictionary(BuildContext context, WidgetRef ref) =>
    runAction(context, () async {
      if (!await requireIme(context, ref) || !context.mounted) return;
      final words = await ref.read(userWordsProvider.future);
      final groups = await ref.read(installedDictionariesProvider.future);
      final online = await ref.read(onlineLibraryProvider.future);
      final catalog = await ref.read(catalogProvider.future);
      if (!context.mounted) return;
      final result = await showDialog<(_BackupScope, Set<String>)>(
        context: context,
        builder: (_) => _BackupDialog(groups: groups),
      );
      if (result == null || !context.mounted) return;
      final (scope, ids) = result;
      final owned = {for (final group in groups) ...group.ownedIds};
      final selectedGroups = switch (scope) {
        _BackupScope.all => groups,
        _BackupScope.personal => <InstalledDictionary>[],
        _BackupScope.groups =>
          groups.where((group) => ids.contains(group.id)).toList(),
      };
      final members = {for (final group in selectedGroups) ...group.wordIds};
      final selected = switch (scope) {
        _BackupScope.all => words,
        _BackupScope.personal =>
          words.where((row) => !owned.contains(row.id)).toList(),
        _BackupScope.groups =>
          words.where((row) => members.contains(row.id)).toList(),
      };
      final installed = {
        for (final source in [...catalog, ...online.subscriptions])
          if ((scope == _BackupScope.groups ? selectedGroups : groups).any(
            (group) => group.matchesSource(source),
          ))
            source.id,
      };
      final sources = scope == _BackupScope.groups
          ? OnlineLibrary(
              favorites: installed,
              subscriptions: online.subscriptions
                  .where((source) => installed.contains(source.id))
                  .toList(),
            )
          : online.copyWith(favorites: {...online.favorites, ...installed});
      await exportWords(
        context,
        selected,
        groups: selectedGroups,
        backupOnly: true,
        online: sources,
      );
    });

enum _BackupScope {
  all('完整备份', '包含全部系统词条、安装分组、收藏和订阅。'),
  personal('个人词与来源清单', '保留个人录入或编辑的词条，以及收藏、订阅和已安装词库的来源。'),
  groups('选中词库分组', '仅备份所选分组中的词条及对应来源。');

  const _BackupScope(this.label, this.description);
  final String label;
  final String description;
}

class _BackupDialog extends HookWidget {
  const _BackupDialog({required this.groups});
  final List<InstalledDictionary> groups;

  @override
  Widget build(BuildContext context) {
    final scope = useState(_BackupScope.all);
    final ids = useState(<String>{});
    return AlertDialog(
      title: const Text('选择备份范围'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final choice in _BackupScope.values)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  scope.value == choice
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(choice.label),
                subtitle: Text(choice.description),
                enabled: choice != _BackupScope.groups || groups.isNotEmpty,
                onTap: () => scope.value = choice,
              ),
            if (scope.value == _BackupScope.groups)
              for (final group in groups)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(group.name),
                  value: ids.value.contains(group.id),
                  onChanged: (checked) {
                    final next = {...ids.value};
                    if (checked == true) {
                      next.add(group.id);
                    } else {
                      next.remove(group.id);
                    }
                    ids.value = next;
                  },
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
          onPressed: scope.value == _BackupScope.groups && ids.value.isEmpty
              ? null
              : () => Navigator.pop(context, (scope.value, ids.value)),
          child: const Text('保存备份'),
        ),
      ],
    );
  }
}

Future<bool> confirmRestore(
  BuildContext context,
  List<TableEntryData> incoming,
  List<TableEntryData> existing,
  OnlineLibrary online,
) async {
  final keys = {
    for (final row in existing) (row.word, row.shortcut, row.locale): row,
  };
  final added = <TableEntryData>[];
  final duplicate = <TableEntryData>[];
  final conflicts = <TableEntryData>[];
  for (final row in incoming) {
    final previous = keys[(row.word, row.shortcut, row.locale)];
    if (previous == null) {
      added.add(row);
    } else if (previous.frequency == row.frequency) {
      duplicate.add(row);
    } else {
      conflicts.add(row);
    }
  }

  return await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('确认恢复备份'),
          content: SizedBox(
            width: 480,
            height: MediaQuery.sizeOf(context).height * .42,
            child: ListView(
              children: [
                for (final (title, rows) in [
                  ('新增', added),
                  ('已有相同词条', duplicate),
                  ('已有词频冲突', conflicts),
                ])
                  ListTile(
                    title: Text('$title · ${rows.length}'),
                    trailing: rows.isEmpty
                        ? null
                        : const Icon(Icons.chevron_right),
                    onTap: rows.isEmpty
                        ? null
                        : () => Navigator.of(dialog).push<void>(
                            MaterialPageRoute(
                              builder: (_) => DictionaryPage(
                                title: title,
                                body: ListView.builder(
                                  itemCount: rows.length,
                                  itemBuilder: (_, index) =>
                                      WordTile(word: rows[index]),
                                ),
                              ),
                            ),
                          ),
                  ),
                if (conflicts.isNotEmpty) const Text('恢复时保留设备已有词条与词频。'),
                if (online.hasSources)
                  Text(
                    '合并 ${online.favorites.length} 个收藏和 ${online.subscriptions.length} 个自定义订阅。',
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('恢复'),
            ),
          ],
        ),
      ) ==
      true;
}
