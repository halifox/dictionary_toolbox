import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../generated/dictionary_api.g.dart';
import '../models/installed_dictionary.dart';
import '../models/keyboard_target.dart';
import '../providers/dictionary_providers.dart';
import '../services/dictionary_exchange.dart';

class DictionaryPage extends StatelessWidget {
  const DictionaryPage({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.bottom,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title), actions: actions),
    body: Column(
      children: [
        const DictionaryTaskBanner(),
        Expanded(child: body),
        if (bottom != null) SafeArea(top: false, child: bottom!),
      ],
    ),
  );
}

class DictionaryTaskBanner extends ConsumerWidget {
  const DictionaryTaskBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final task = ref.watch(dictionaryTaskProvider);
    if (task == null) return const SizedBox.shrink();
    return Material(
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: Column(
        children: [
          ListTile(
            dense: true,
            title: Text(task.message, semanticsLabel: task.message),
            trailing: task.canCancel
                ? TextButton(
                    onPressed: ref
                        .read(dictionaryTaskProvider.notifier)
                        .cancelDownload,
                    child: const Text('取消下载'),
                  )
                : null,
          ),
          LinearProgressIndicator(value: task.fraction?.clamp(0, 1)),
        ],
      ),
    );
  }
}

class PageIntro extends StatelessWidget {
  const PageIntro({
    super.key,
    required this.title,
    required this.description,
    required this.icon,
    this.action,
  });

  final String title;
  final String description;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card.filled(
      color: colors.primaryContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(36),
          topRight: Radius.circular(36),
          bottomLeft: Radius.circular(36),
          bottomRight: Radius.circular(16),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Material(
              color: colors.primary,
              shape: const StadiumBorder(),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 9,
                ),
                child: Icon(icon, color: colors.onPrimary, size: 23),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              style: theme.textTheme.displaySmall?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onPrimaryContainer,
              ),
            ),
            if (action != null) ...[const SizedBox(height: 18), action!],
          ],
        ),
      ),
    );
  }
}

class PageNotice extends StatelessWidget {
  const PageNotice({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 44, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          if (message != null) ...[
            const SizedBox(height: 8),
            Text(message!, textAlign: TextAlign.center),
          ],
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

class WordTile extends StatelessWidget {
  const WordTile({
    super.key,
    required this.word,
    this.onTap,
    this.selected,
    this.onLongPress,
  });

  final TableEntryData word;
  final VoidCallback? onTap;
  final bool? selected;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    onLongPress: onLongPress,
    selected: selected ?? false,
    leading: selected == null
        ? const Icon(Icons.short_text_rounded)
        : Checkbox(
            value: selected,
            onChanged: onTap == null ? null : (_) => onTap!(),
          ),
    title: Text(word.word),
    subtitle: Text(
      [
        if (word.shortcut?.isNotEmpty ?? false) word.shortcut!,
        localeLabel(word.locale),
        if (word.frequency != null) '词频 ${word.frequency}',
      ].join(' · '),
    ),
  );
}

String localeLabel(String? locale) => switch (locale) {
  null || '' => '所有语言',
  'zh_CN' => '简体中文',
  'zh_TW' => '繁体中文',
  'zh_HK' => '香港繁体',
  'en_US' => '英语（美国）',
  _ => locale,
};

Future<bool> confirmAction(
  BuildContext context,
  String title,
  String description,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(description),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确认'),
          ),
        ],
      ),
    ) ??
    false;

void showMessage(BuildContext context, Object message) {
  if (!context.mounted) return;
  final display = message.toString().replaceFirst(
    RegExp(r'^(FormatException|Bad state|Exception): '),
    '',
  );
  final messenger = ScaffoldMessenger.of(context);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(display), behavior: SnackBarBehavior.floating),
    );
}

Future<void> runAction(
  BuildContext context,
  Future<void> Function() action,
) async {
  try {
    await action();
  } on Object catch (error) {
    if (context.mounted) showMessage(context, error);
  }
}

Future<void> openImeSettings(BuildContext context, WidgetRef ref) =>
    runAction(context, () => ref.read(dictionaryApiProvider).openImeSettings());

Future<bool> requireIme(BuildContext context, WidgetRef ref) async {
  if (await ref.read(dictionaryApiProvider).checkImeStatus()) return true;
  if (!context.mounted) return false;
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.keyboard_rounded),
      title: const Text('启用 PureDict'),
      content: const Text(
        '在 Android 的屏幕键盘设置中启用 PureDict，系统词典才能读写。启用后返回即可，日常输入可以继续使用原来的键盘。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('稍后'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('打开设置'),
        ),
      ],
    ),
  );
  if (open == true && context.mounted) await openImeSettings(context, ref);
  return false;
}

Future<KeyboardTarget?> pickKeyboardTarget(BuildContext context) =>
    showModalBottomSheet<KeyboardTarget>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final target in KeyboardTarget.values)
              ListTile(
                leading: const Icon(Icons.keyboard_outlined),
                title: Text(target.label),
                subtitle: Text(target.instructions),
                onTap: () => Navigator.pop(context, target),
              ),
          ],
        ),
      ),
    );

Future<void> exportWords(
  BuildContext context,
  List<TableEntryData> words, {
  List<InstalledDictionary> groups = const [],
  bool backupOnly = false,
  KeyboardTarget? target,
}) async {
  final format = backupOnly
      ? ExportFormat.backup
      : target?.format ??
            await showModalBottomSheet<ExportFormat>(
              context: context,
              builder: (context) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final format in ExportFormat.values)
                      ListTile(
                        leading: const Icon(Icons.file_download_outlined),
                        title: Text(format.label),
                        subtitle: Text(switch (format) {
                          ExportFormat.backup => '保留词条、快捷码、语言和词频',
                          ExportFormat.tsv => '制表符文本，可再次导入 PureDict',
                          ExportFormat.gboard => '在 Gboard 的个人词典中导入 ZIP',
                          ExportFormat.rime => '保留词条、编码和词频',
                        }),
                        onTap: () => Navigator.pop(context, format),
                      ),
                  ],
                ),
              ),
            );
  if (format == null || !context.mounted) return;
  var rows = words;
  if (target == KeyboardTarget.rime) {
    rows = words
        .where((word) => word.shortcut?.trim().isNotEmpty == true)
        .toList();
    final missing = words.length - rows.length;
    if (rows.isEmpty) {
      showMessage(context, '选中的词条没有可用于 Rime 的编码。');
      return;
    }
    if (missing > 0 &&
        !await confirmAction(
          context,
          '存在无编码词条',
          '导出 ${rows.length} 条带编码词条，跳过 $missing 条无编码词条。',
        )) {
      return;
    }
    if (!context.mounted) return;
  }
  await runAction(context, () async {
    final result = await FilePicker.saveFile(
      fileName: format == ExportFormat.rime
          ? 'puredict.dict.yaml'
          : 'PureDict-${DateTime.now().millisecondsSinceEpoch}.${format.extension}',
      mimeType: format.mimeType,
      bytes: DictionaryExchange().encode(rows, format, groups: groups),
    );
    if (result != null && context.mounted) {
      showMessage(context, '已导出 ${rows.length} 条词条 · ${format.label}');
    }
  });
}
