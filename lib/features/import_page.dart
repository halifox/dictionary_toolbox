import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/dictionary_source.dart';
import '../models/ime_format.dart';
import '../providers/dictionary_providers.dart';
import 'dictionary_draft_page.dart';
import 'dictionary_ui.dart';
import 'mapped_table_page.dart';
import 'preview_page.dart';

class ImportPage extends HookConsumerWidget {
  const ImportPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedFormat = useState(ImeFormat.unknown);
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final formatLabel =
        ImeFormatInfo.allFormats
            .where((item) => item.format == selectedFormat.value)
            .firstOrNull
            ?.displayName ??
        '按扩展名自动识别';

    return ListView(
      key: const PageStorageKey('import'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        PageIntro(
          title: '导入与转换',
          description: '选择一个或多个文件，预览后可以写入系统词典，或直接导出成另一种格式。',
          icon: Icons.swap_horiz_rounded,
          action: FilledButton.icon(
            icon: const Icon(Icons.folder_open_rounded),
            label: const Text('选择词库文件'),
            onPressed: busy
                ? null
                : () => selectImportFiles(context, ref, selectedFormat.value),
          ),
        ),
        const SizedBox(height: 16),
        Card.filled(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 7,
            ),
            leading: const Icon(Icons.tune_rounded),
            title: const Text('文件格式'),
            subtitle: Text(formatLabel),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: busy
                ? null
                : () async {
                    final result = await pickFormat(context);
                    if (context.mounted && result != null) {
                      selectedFormat.value = result;
                    }
                  },
          ),
        ),
        const SizedBox(height: 10),
        Card.filled(
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 7,
            ),
            leading: const Icon(Icons.link_rounded),
            title: const Text('从外链导入'),
            subtitle: const Text('输入词库文件的 HTTPS 下载地址'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: busy
                ? null
                : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const LinkImportPage(),
                    ),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Text(
          '文本词库如果共用 .txt 扩展名，需要选择来源格式。Rime 外层词表和子表可以一起选，也可选择 Rime 格式后导入词表 ZIP。',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 12),
        ListTile(
          leading: const Icon(Icons.table_chart_outlined),
          title: const Text('映射 CSV / TSV 列'),
          onTap: busy ? null : () => openMappedTable(context),
        ),
        ListTile(
          leading: const Icon(Icons.edit_note_rounded),
          title: const Text('整理草稿'),
          onTap: () => Navigator.of(
            context,
          ).push<void>(MaterialPageRoute(builder: (_) => const DraftsPage())),
        ),
      ],
    );
  }
}

Future<void> selectImportFiles(
  BuildContext context,
  WidgetRef ref,
  ImeFormat format,
) => runAction(context, () async {
  final inputs = await pickDictionaryFiles();
  if (inputs.isEmpty || !context.mounted) return;
  if (format == ImeFormat.unknown && await tryMapTable(context, inputs)) return;
  if (!context.mounted) return;
  final preview = await ref
      .read(dictionaryTaskProvider.notifier)
      .parse(inputs, format);
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => PreviewPage(preview: preview)),
  );
});

Future<ImeFormat?> pickFormat(BuildContext context) =>
    showModalBottomSheet<ImeFormat>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _FormatPicker(),
    );

class _FormatPicker extends HookWidget {
  const _FormatPicker();

  @override
  Widget build(BuildContext context) {
    final query = useState('');
    final formats = ImeFormatInfo.allFormats
        .where(
          (format) => '${format.displayName} ${format.extensions.join(' ')}'
              .toLowerCase()
              .contains(query.value.trim().toLowerCase()),
        )
        .toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: SearchBar(
                leading: const Icon(Icons.search_rounded),
                hintText: '搜索格式或扩展名',
                onChanged: (value) => query.value = value,
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: formats.length + 1,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return ListTile(
                      leading: const Icon(Icons.auto_awesome_outlined),
                      title: const Text('按扩展名自动识别'),
                      onTap: () => Navigator.pop(context, ImeFormat.unknown),
                    );
                  }
                  final format = formats[index - 1];
                  return ListTile(
                    leading: Icon(format.icon),
                    title: Text(format.displayName),
                    subtitle: Text(format.extensions.join('  ')),
                    trailing: format.wikiUrl == null
                        ? null
                        : IconButton(
                            tooltip: '查看格式说明',
                            icon: const Icon(Icons.open_in_new_rounded),
                            onPressed: () => runAction(context, () async {
                              if (!await launchUrl(
                                Uri.parse(format.wikiUrl!),
                                mode: LaunchMode.externalApplication,
                              )) {
                                throw StateError('无法打开格式说明。');
                              }
                            }),
                          ),
                    onTap: () => Navigator.pop(context, format.format),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class LinkImportPage extends HookConsumerWidget {
  const LinkImportPage({
    super.key,
    this.initialUrl = '',
    this.oldSource,
    this.subscribe = false,
  });

  final String initialUrl;
  final DictionarySource? oldSource;
  final bool subscribe;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller = useTextEditingController(
      text: oldSource?.files.firstOrNull ?? initialUrl,
    );
    final name = useTextEditingController(text: oldSource?.title);
    final selected = useState(oldSource?.format ?? ImeFormat.unknown);
    final scheme = useState(oldSource?.scheme);
    final keep = useState(oldSource != null || subscribe);
    final busy = ref.watch(dictionaryTaskProvider) != null;
    final label =
        ImeFormatInfo.allFormats
            .where((item) => item.format == selected.value)
            .firstOrNull
            ?.displayName ??
        '按扩展名自动识别';

    return DictionaryPage(
      title: '从外链导入',
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const PageIntro(
            title: '下载词库文件',
            description: '粘贴原始文件地址，下载后可以先检查词条。',
            icon: Icons.link_rounded,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: controller,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'HTTPS 下载地址'),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('保存为订阅'),
            value: keep.value,
            onChanged: oldSource != null ? null : (value) => keep.value = value,
          ),
          if (keep.value) ...[
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: '词库名称（可选）'),
            ),
            ListTile(
              title: const Text('输入方案'),
              trailing: DropdownButton<InputScheme>(
                value: scheme.value ?? InputScheme.other,
                items: [
                  for (final entry in InputScheme.values)
                    DropdownMenuItem(value: entry, child: Text(entry.label)),
                ],
                onChanged: (value) => scheme.value = value,
              ),
            ),
          ],
          Card.filled(
            child: ListTile(
              title: const Text('文件格式'),
              subtitle: Text(label),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final result = await pickFormat(context);
                if (result != null && context.mounted) selected.value = result;
              },
            ),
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
                    final uri = Uri.tryParse(controller.text.trim());
                    if (uri == null ||
                        uri.scheme != 'https' ||
                        uri.host.isEmpty ||
                        uri.userInfo.isNotEmpty) {
                      throw const FormatException('请输入有效的 HTTPS 下载地址。');
                    }
                    final source = DictionarySource(
                      id: oldSource?.id ?? 'url:$uri',
                      title: name.text.trim().isNotEmpty
                          ? name.text.trim()
                          : uri.pathSegments.lastOrNull?.trim().isNotEmpty ==
                                true
                          ? uri.pathSegments.last
                          : uri.host,
                      publisher: uri.host,
                      category: '自定义来源',
                      format: selected.value,
                      files: [uri.toString()],
                      homepage: uri.toString(),
                      locale: null,
                      scheme: scheme.value,
                    );
                    final preview = await ref
                        .read(dictionaryTaskProvider.notifier)
                        .download(source, refresh: keep.value);
                    if (!context.mounted) return;
                    if (keep.value) {
                      await ref
                          .read(onlineLibraryProvider.notifier)
                          .subscribe(source);
                    }
                    if (!context.mounted) return;
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => PreviewPage(preview: preview),
                      ),
                    );
                  }),
            icon: const Icon(Icons.download_rounded),
            label: const Text('下载并预览'),
          ),
        ),
      ),
    );
  }
}
