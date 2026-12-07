import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:material_ui/material_ui.dart';

import '../models/dictionary_change.dart';
import '../services/dictionary_updates.dart';
import 'dictionary_ui.dart';

Future<bool?> showDictionaryUpdate(
  BuildContext context,
  DictionaryUpdatePlan plan,
) => showModalBottomSheet<bool>(
  context: context,
  isScrollControlled: true,
  builder: (_) => _UpdateSheet(plan: plan),
);

class _UpdateSheet extends HookWidget {
  const _UpdateSheet({required this.plan});

  final DictionaryUpdatePlan plan;

  @override
  Widget build(BuildContext context) {
    final remove = useState(false);
    final sections = [
      ('新增词条', plan.additions),
      ('编码变化', plan.codeChanges.toList()),
      ('词频变化', plan.frequencyChanges.toList()),
      ('上游移除', plan.removals),
    ];
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                '词库更新差异',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  for (final (title, changes) in sections)
                    if (changes.isEmpty)
                      ListTile(title: Text('$title · 0'))
                    else
                      ExpansionTile(
                        key: ValueKey(title),
                        title: Text('$title · ${changes.length}'),
                        children: [
                          for (final change in changes.take(8))
                            ListTile(title: Text(_example(change))),
                          if (changes.length > 8)
                            ListTile(
                              title: Text('查看全部 ${changes.length} 条'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (_) => DictionaryPage(
                                    title: title,
                                    body: ListView.builder(
                                      itemCount: changes.length,
                                      itemBuilder: (_, index) => ListTile(
                                        title: Text(_example(changes[index])),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                  if (plan.protectedCount > 0)
                    ListTile(
                      title: Text('保留 ${plan.protectedCount} 条词条'),
                      subtitle: const Text('包含个人修改、共享词条或缺少来源快照的旧记录。'),
                    ),
                  if (plan.removals.isNotEmpty)
                    SwitchListTile(
                      title: const Text('同步移除上游已删除的词条'),
                      subtitle: const Text('只移除当前词库独占且内容未经修改的条目。'),
                      value: remove.value,
                      onChanged: (value) => remove.value = value,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: () => Navigator.pop(context, remove.value),
                child: const Text('确认更新'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _example(DictionaryChange change) {
    final before = change.before;
    final after = change.after;
    final word = (after ?? before)!.word;
    if (before == null || after == null) {
      return '$word · ${(after ?? before)!.shortcut ?? '无编码'}';
    }
    final beforeCode = before.originalCode ?? before.shortcut;
    final afterCode = after.originalCode ?? after.shortcut;
    if (beforeCode != afterCode) {
      return '$word · ${beforeCode ?? '无编码'} → ${afterCode ?? '无编码'}'
          '${before.frequency == after.frequency ? '' : ' · 词频 ${before.frequency} → ${after.frequency}'}';
    }
    final original =
        before.originalWeight != null && after.originalWeight != null;
    return '$word · 词频 ${original ? before.originalWeight : before.frequency}'
        ' → ${original ? after.originalWeight : after.frequency}';
  }
}
