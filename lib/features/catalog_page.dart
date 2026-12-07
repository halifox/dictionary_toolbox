import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/dictionary_source.dart';
import '../providers/dictionary_providers.dart';
import '../models/online_library.dart';
import 'dictionary_ui.dart';
import 'import_page.dart';
import 'preview_page.dart';

class CatalogPage extends HookConsumerWidget {
  const CatalogPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final catalog = ref.watch(catalogProvider);
    final query = useState('');
    final publisher = useState('全部来源');
    final category = useState<String?>(null);
    final scheme = useState<InputScheme?>(null);
    final favoritesOnly = useState(false);
    final online =
        ref.watch(onlineLibraryProvider).value ?? const OnlineLibrary();
    return catalog.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => PageNotice(
        icon: Icons.cloud_off_rounded,
        title: '词库目录无法读取',
        message: error.toString(),
        action: FilledButton(
          onPressed: () => ref.invalidate(catalogProvider),
          child: const Text('重试'),
        ),
      ),
      data: (builtIn) {
        final sources = [...builtIn, ...online.subscriptions];
        final publishers = [
          '全部来源',
          ...sources.map((source) => source.publisher).toSet(),
        ];
        final categories =
            sources
                .where(
                  (source) =>
                      publisher.value == '全部来源' ||
                      source.publisher == publisher.value,
                )
                .map((source) => source.category)
                .toSet()
                .toList()
              ..sort();
        final term = query.value.trim().toLowerCase();
        final results = sources
            .where((source) {
              if (publisher.value != '全部来源' &&
                  source.publisher != publisher.value) {
                return false;
              }
              if (category.value != null && source.category != category.value) {
                return false;
              }
              if (scheme.value != null && source.inputScheme != scheme.value) {
                return false;
              }
              if (favoritesOnly.value &&
                  !online.favorites.contains(source.id)) {
                return false;
              }
              return term.isEmpty ||
                  [
                    source.title,
                    source.publisher,
                    source.category,
                    source.description,
                  ].any((field) => field.toLowerCase().contains(term));
            })
            .toList(growable: false);

        return CustomScrollView(
          key: const PageStorageKey('catalog'),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
              sliver: SliverList.list(
                children: [
                  const PageIntro(
                    icon: Icons.library_books_rounded,
                    title: '发现词库',
                    description: '从原发布地址按需下载拼音、五笔、仓颉和各类专业词表。',
                  ),
                  const SizedBox(height: 16),
                  SearchBar(
                    hintText: '搜索词库、主题或来源',
                    leading: const Icon(Icons.search_rounded),
                    padding: const WidgetStatePropertyAll(
                      EdgeInsets.symmetric(horizontal: 16),
                    ),
                    onChanged: (value) => query.value = value,
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      FilterChip(
                        label: const Text('收藏'),
                        selected: favoritesOnly.value,
                        onSelected: (selected) =>
                            favoritesOnly.value = selected,
                      ),
                      PopupMenuButton<InputScheme>(
                        tooltip: '按输入方案筛选',
                        onSelected: (selected) => scheme.value = selected,
                        itemBuilder: (_) => [
                          for (final value in InputScheme.values)
                            PopupMenuItem(
                              value: value,
                              child: Text(value.label),
                            ),
                        ],
                        child: Chip(label: Text(scheme.value?.label ?? '输入方案')),
                      ),
                      if (scheme.value != null)
                        ActionChip(
                          label: const Text('清除方案'),
                          onPressed: () => scheme.value = null,
                        ),
                      ActionChip(
                        avatar: const Icon(Icons.add, size: 17),
                        label: const Text('添加订阅'),
                        onPressed: () => Navigator.of(context).push<void>(
                          MaterialPageRoute(
                            builder: (_) =>
                                const LinkImportPage(subscribe: true),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final source in publishers)
                          ChoiceChip(
                            label: Text(source),
                            selected: publisher.value == source,
                            onSelected: (_) {
                              publisher.value = source;
                              category.value = null;
                            },
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${results.length} 个词库',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      PopupMenuButton<String>(
                        tooltip: '按类别筛选',
                        onSelected: (value) =>
                            category.value = value.isEmpty ? null : value,
                        itemBuilder: (context) => [
                          const PopupMenuItem(value: '', child: Text('全部类别')),
                          for (final category in categories)
                            PopupMenuItem(
                              value: category,
                              child: Text(category),
                            ),
                        ],
                        child: Chip(
                          avatar: const Icon(Icons.tune_rounded, size: 18),
                          label: Text(category.value ?? '全部类别'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (results.isEmpty)
              const SliverToBoxAdapter(
                child: PageNotice(
                  icon: Icons.search_off_rounded,
                  title: '没有符合条件的词库',
                  message: '可以更换关键词、来源或类别。',
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                sliver: SliverList.builder(
                  itemCount: results.length,
                  itemBuilder: (context, index) =>
                      _SourceTile(source: results[index]),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SourceTile extends StatelessWidget {
  const _SourceTile({required this.source});

  final DictionarySource source;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card.filled(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 7,
          ),
          leading: CircleAvatar(
            backgroundColor: colors.tertiaryContainer,
            foregroundColor: colors.onTertiaryContainer,
            child: const Icon(Icons.text_snippet_outlined, size: 21),
          ),
          title: Text(
            source.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text('${source.publisher} · ${source.category}'),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => SourceDetailPage(source: source),
            ),
          ),
        ),
      ),
    );
  }
}

class SourceDetailPage extends ConsumerWidget {
  const SourceDetailPage({super.key, required this.source});

  final DictionarySource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online =
        ref.watch(onlineLibraryProvider).value ?? const OnlineLibrary();
    final source =
        online.subscriptions
            .where((entry) => entry.id == this.source.id)
            .firstOrNull ??
        this.source;
    final groups = ref.watch(installedDictionariesProvider).value ?? [];
    final installed = groups.any((group) => group.matchesSource(source));
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final favorite = online.favorites.contains(source.id);
    final saved = online.subscriptions.any((entry) => entry.id == source.id);
    final check = online.checks[source.id];
    return DictionaryPage(
      title: '词库详情',
      actions: [
        IconButton(
          tooltip: favorite ? '取消收藏' : '收藏词库',
          icon: Icon(
            favorite ? Icons.star_rounded : Icons.star_outline_rounded,
          ),
          onPressed: () => runAction(
            context,
            () => ref
                .read(onlineLibraryProvider.notifier)
                .toggleFavorite(source.id),
          ),
        ),
        if (saved)
          PopupMenuButton<String>(
            tooltip: '管理订阅',
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'edit', child: Text('编辑订阅')),
              PopupMenuItem(value: 'remove', child: Text('取消订阅')),
            ],
            onSelected: (value) => runAction(context, () async {
              if (value == 'edit') {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => LinkImportPage(oldSource: source),
                  ),
                );
              } else if (await confirmAction(
                    context,
                    '取消订阅',
                    '取消后将从订阅列表移除此来源。',
                  ) &&
                  context.mounted) {
                await ref
                    .read(onlineLibraryProvider.notifier)
                    .unsubscribe(source.id);
                if (context.mounted) Navigator.pop(context);
              }
            }),
          ),
      ],
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          PageIntro(
            title: source.title,
            description: '${source.publisher} · ${source.category}',
            icon: Icons.book_outlined,
          ),
          const SizedBox(height: 16),
          Card.filled(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.language_rounded),
                  title: const Text('语言'),
                  trailing: Text(localeLabel(source.locale)),
                ),
                ListTile(
                  leading: const Icon(Icons.keyboard_alt_outlined),
                  title: const Text('输入方案'),
                  trailing: Text(source.inputScheme.label),
                ),
                if (check != null)
                  ListTile(
                    leading: const Icon(Icons.fact_check_outlined),
                    title: Text(check.status.label),
                    subtitle: Text(
                      '${formatCheckTime(context, check.time)} · ${check.detail}',
                    ),
                  ),
                if (source.updatedAt case final String updatedAt
                    when updatedAt.isNotEmpty)
                  ListTile(
                    leading: const Icon(Icons.event_outlined),
                    title: const Text('目录记录时间'),
                    subtitle: Text(updatedAt),
                  ),
                if (source.license case final String license)
                  ListTile(
                    leading: const Icon(Icons.description_outlined),
                    title: const Text('上游许可'),
                    trailing: Text(license),
                  ),
                ListTile(
                  leading: const Icon(Icons.outbound_outlined),
                  title: const Text('打开原始发布页'),
                  onTap: () => runAction(context, () async {
                    final uri = Uri.parse(source.homepage);
                    if (!await launchUrl(
                      uri,
                      mode: LaunchMode.externalApplication,
                    )) {
                      throw StateError('无法打开发布页。');
                    }
                  }),
                ),
              ],
            ),
          ),
          if (source.description.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text(source.description),
          ],
        ],
      ),
      bottom: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: Icon(
              installed ? Icons.refresh_rounded : Icons.download_rounded,
            ),
            label: Text(installed ? '重新下载并检查更新' : '下载并预览'),
            onPressed: busy
                ? null
                : () => runAction(context, () async {
                    final preview = await ref
                        .read(dictionaryTaskProvider.notifier)
                        .download(source, refresh: installed);
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PreviewPage(preview: preview),
                      ),
                    );
                  }),
          ),
        ),
      ),
    );
  }
}

String formatCheckTime(BuildContext context, DateTime time) {
  final localizations = MaterialLocalizations.of(context);
  final local = time.toLocal();
  return '${localizations.formatShortDate(local)} ${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
}
