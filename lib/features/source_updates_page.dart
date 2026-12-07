import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/online_library.dart';
import '../providers/dictionary_providers.dart';
import 'catalog_page.dart';
import 'dictionary_ui.dart';
import 'import_page.dart';

class SourceUpdatesPage extends ConsumerWidget {
  const SourceUpdatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groups = ref.watch(installedDictionariesProvider).value ?? [];
    final library =
        ref.watch(onlineLibraryProvider).value ?? const OnlineLibrary();
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final catalogState = ref.watch(catalogProvider);
    final catalog = catalogState.value;
    final sources = [
      for (final source in [...?catalog, ...library.subscriptions])
        if (library.favorites.contains(source.id) ||
            library.subscriptions.any((entry) => entry.id == source.id) ||
            groups.any((group) => group.matchesSource(source)))
          source,
    ];
    return DictionaryPage(
      title: '词库更新',
      actions: [
        IconButton(
          tooltip: '添加订阅',
          icon: const Icon(Icons.add_link),
          onPressed: busy
              ? null
              : () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const LinkImportPage(subscribe: true),
                  ),
                ),
        ),
      ],
      body: catalogState.hasError && sources.isEmpty
          ? PageNotice(
              icon: Icons.cloud_off_outlined,
              title: '词库目录无法读取',
              message: catalogState.error.toString(),
              action: TextButton(
                onPressed: () => ref.invalidate(catalogProvider),
                child: const Text('重试'),
              ),
            )
          : catalog == null && sources.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : sources.isEmpty
          ? const PageNotice(
              icon: Icons.cloud_sync_outlined,
              title: '还没有需要关注的在线词库',
              message: '已安装、收藏和订阅的在线词库会显示在这里。',
            )
          : ListView.builder(
              itemCount: sources.length,
              itemBuilder: (context, index) {
                final source = sources[index];
                final check = library.checks[source.id];
                return ListTile(
                  leading: Icon(switch (check?.status) {
                    SourceStatus.changed => Icons.update_rounded,
                    SourceStatus.failed => Icons.error_outline,
                    _ => Icons.cloud_download_outlined,
                  }),
                  title: Text(source.title),
                  subtitle: Text(
                    check == null
                        ? '尚未检查'
                        : '${check.status.label} · ${formatCheckTime(context, check.time)}\n${check.detail}',
                  ),
                  onTap: busy
                      ? null
                      : () => Navigator.push<void>(
                          context,
                          MaterialPageRoute(
                            builder: (_) => SourceDetailPage(source: source),
                          ),
                        ),
                );
              },
            ),
      bottom: Padding(
        padding: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: busy || sources.isEmpty
              ? null
              : () => runAction(context, () async {
                  await ref
                      .read(dictionaryTaskProvider.notifier)
                      .checkSources(sources);
                  if (context.mounted) {
                    showMessage(context, '已检查 ${sources.length} 份词库');
                  }
                }),
          icon: const Icon(Icons.refresh),
          label: const Text('检查全部'),
        ),
      ),
    );
  }
}
