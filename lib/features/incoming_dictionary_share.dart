import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../generated/dictionary_api.g.dart';
import '../models/ime_format.dart';
import '../providers/dictionary_providers.dart';
import '../services/dictionary_drafts.dart';
import '../services/dictionary_files.dart';
import 'dictionary_draft_page.dart';
import 'dictionary_ui.dart';
import 'import_page.dart';
import 'mapped_table_page.dart';
import 'preview_page.dart';

class IncomingDictionaryShare extends HookConsumerWidget {
  const IncomingDictionaryShare({super.key, required this.child});
  final Widget child;

  static const _channel = MethodChannel('dictionary_toolbox/incoming_share');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receiving = useRef(false);
    Future<void> drain() async {
      if (receiving.value ||
          !context.mounted ||
          ref.read(dictionaryTaskProvider) != null) {
        return;
      }
      receiving.value = true;
      try {
        while (context.mounted && ref.read(dictionaryTaskProvider) == null) {
          final payload = await _channel.invokeMapMethod<String, dynamic>(
            'take',
          );
          if (payload == null || !context.mounted) return;
          await runAction(context, () async {
            if (payload['error'] case final String error) {
              throw FormatException(error);
            }
            if (payload['files'] case final List<dynamic> files) {
              final imports = [
                for (final file in files)
                  ImportFile(file['name'] as String, file['path'] as String),
              ];
              try {
                if (await tryMapTable(context, imports) || !context.mounted) {
                  return;
                }
                final preview = await ref
                    .read(dictionaryTaskProvider.notifier)
                    .parse(imports, ImeFormat.unknown);
                if (!context.mounted) return;
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => PreviewPage(preview: preview),
                  ),
                );
              } finally {
                for (final file in imports) {
                  final local = File(file.path);
                  if (await local.exists()) await local.delete();
                }
              }
            } else if (payload['text'] case final String value
                when value.trim().isNotEmpty) {
              final text = value.trim();
              final uri = Uri.tryParse(text);
              if (uri != null &&
                  uri.scheme == 'https' &&
                  uri.hasAuthority &&
                  uri.userInfo.isEmpty &&
                  !text.contains(RegExp(r'\s'))) {
                await Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => LinkImportPage(initialUrl: text),
                  ),
                );
              } else {
                await openDraft(
                  context,
                  DictionaryDraft.create('分享词条', [
                    TableEntryData(word: text, locale: 'zh_CN'),
                  ]),
                );
              }
            }
          });
        }
      } on MissingPluginException {
        return;
      } on PlatformException catch (error) {
        if (context.mounted) showMessage(context, error);
      } finally {
        receiving.value = false;
      }
    }

    ref.listen(dictionaryTaskProvider, (previous, next) {
      if (previous != null && next == null) drain();
    });
    useEffect(() {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'available') await drain();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => drain());
      return () => _channel.setMethodCallHandler(null);
    }, const []);
    return child;
  }
}
