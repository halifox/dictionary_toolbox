import 'package:hooks_riverpod/hooks_riverpod.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_source.dart';
import '../models/dictionary_words.dart';
import '../models/ime_format.dart';
import '../models/installed_dictionary.dart';
import '../services/dictionary_catalog.dart';
import '../services/dictionary_drafts.dart';
import '../services/dictionary_files.dart';
import '../services/dictionary_storage.dart';
import '../services/dictionary_updates.dart';
import '../services/online_library.dart';
import '../services/system_dictionary.dart';

final dictionaryApiProvider = Provider((ref) => DictionaryApi());
final dictionaryStorageProvider = Provider((ref) => DictionaryStorage());
final dictionaryFilesProvider = Provider((ref) => DictionaryFiles());
final dictionaryDraftsProvider = Provider((ref) => DictionaryDrafts());
final draftsProvider = FutureProvider(
  (ref) => ref.watch(dictionaryDraftsProvider).list(),
);
final systemDictionaryProvider = Provider(
  (ref) => SystemDictionary(
    ref.watch(dictionaryApiProvider),
    ref.watch(dictionaryStorageProvider),
  ),
);

final dictionaryUpdaterProvider = Provider(
  (ref) => DictionaryUpdater(ref.watch(systemDictionaryProvider)),
);

final catalogProvider = FutureProvider<List<DictionarySource>>(
  (ref) => DictionaryCatalog().load(),
);
final onlineLibraryStoreProvider = Provider((ref) => OnlineLibraryStore());
final onlineLibraryProvider =
    AsyncNotifierProvider<OnlineLibraryController, OnlineLibrary>(
      OnlineLibraryController.new,
    );

class OnlineLibraryController extends AsyncNotifier<OnlineLibrary> {
  @override
  Future<OnlineLibrary> build() => ref.read(onlineLibraryStoreProvider).read();

  Future<void> _change(OnlineLibrary Function(OnlineLibrary) change) async {
    final value = await ref.read(onlineLibraryStoreProvider).update(change);
    if (ref.mounted) state = AsyncData(value);
  }

  Future<void> toggleFavorite(String id) => _change((library) {
    final favorites = {...library.favorites};
    if (!favorites.remove(id)) favorites.add(id);
    return library.copyWith(favorites: favorites);
  });

  Future<void> subscribe(DictionarySource source) => _change(
    (library) => library.copyWith(
      subscriptions: [
        ...library.subscriptions.where((entry) => entry.id != source.id),
        source,
      ],
    ),
  );

  Future<void> unsubscribe(String id) => _change(
    (library) => library.copyWith(
      subscriptions: library.subscriptions
          .where((entry) => entry.id != id)
          .toList(),
      favorites: {...library.favorites}..remove(id),
      checks: {...library.checks}..remove(id),
    ),
  );

  Future<void> record(String id, SourceCheck check) => _change(
    (library) => library.copyWith(checks: {...library.checks, id: check}),
  );

  Future<void> restore(OnlineLibrary backup) =>
      _change((library) => library.merge(backup));
}

final imeStatusProvider = FutureProvider<bool>(
  (ref) => ref.watch(dictionaryApiProvider).checkImeStatus(),
);
final userWordsProvider = FutureProvider<List<TableEntryData>>(
  (ref) => ref.watch(systemDictionaryProvider).words(),
);
final installedDictionariesProvider = FutureProvider<List<InstalledDictionary>>(
  (ref) => ref.watch(dictionaryStorageProvider).read(),
);
final dictionaryTaskProvider =
    NotifierProvider<DictionaryTaskController, DictionaryTask?>(
      DictionaryTaskController.new,
    );

class DictionaryTask {
  const DictionaryTask(this.message, {this.fraction, this.canCancel = false});

  final String message;
  final double? fraction;
  final bool canCancel;
}

class DictionaryTaskController extends Notifier<DictionaryTask?> {
  @override
  DictionaryTask? build() => null;

  Future<ImportPreview> download(
    DictionarySource source, {
    bool refresh = false,
  }) => _run('准备下载', () async {
    try {
      final preview = await ref.read(dictionaryFilesProvider).fetch(source, (
        message,
        fraction,
      ) {
        state = DictionaryTask(
          message,
          fraction: fraction,
          canCancel: message.startsWith('下载'),
        );
      }, refresh: refresh);
      await ref
          .read(onlineLibraryProvider.notifier)
          .record(
            source.id,
            SourceCheck(
              SourceStatus.available,
              DateTime.now(),
              '${preview.words.length} 条有效词条',
            ),
          );
      return preview;
    } on Object catch (error) {
      if (!error.toString().contains('已取消')) {
        await ref
            .read(onlineLibraryProvider.notifier)
            .record(
              source.id,
              SourceCheck(
                SourceStatus.failed,
                DateTime.now(),
                error.toString(),
              ),
            );
      }
      rethrow;
    }
  }, canCancel: true);

  Future<void> checkSources(
    List<DictionarySource> sources,
  ) => _run('正在检查在线词库', () async {
    final groups = await ref.read(installedDictionariesProvider.future);
    final permission = await ref.read(imeStatusProvider.future);
    for (final (index, source) in sources.indexed) {
      state = DictionaryTask(
        '检查 ${index + 1}/${sources.length} · ${source.title}',
      );
      SourceCheck check;
      try {
        final preview = await ref
            .read(dictionaryFilesProvider)
            .fetch(source, (_, _) {}, refresh: true);
        if (permission && groups.any((group) => group.matchesSource(source))) {
          final plan = await ref
              .read(dictionaryUpdaterProvider)
              .review(preview);
          final hasChanges =
              plan.additions.isNotEmpty ||
              plan.edits.isNotEmpty ||
              plan.removals.isNotEmpty;
          check = SourceCheck(
            hasChanges ? SourceStatus.changed : SourceStatus.current,
            DateTime.now(),
            '新增 ${plan.additions.length} · 修改 ${plan.edits.length} · 移除 ${plan.removals.length}'
            '${plan.protectedCount == 0 ? '' : ' · 保护 ${plan.protectedCount}'}',
          );
        } else {
          check = SourceCheck(
            SourceStatus.available,
            DateTime.now(),
            '${preview.words.length} 条有效词条',
          );
        }
      } on Object catch (error) {
        check = SourceCheck(
          SourceStatus.failed,
          DateTime.now(),
          error.toString(),
        );
      }
      await ref.read(onlineLibraryProvider.notifier).record(source.id, check);
    }
  });

  void cancelDownload() => ref.read(dictionaryFilesProvider).cancelDownload();

  Future<ImportPreview> parse(List<ImportFile> files, ImeFormat format) => _run(
    '解析词库文件',
    () => ref.read(dictionaryFilesProvider).parse(files, format),
  );

  Future<InstallResult> install(
    ImportPreview preview,
    List<TableEntryData> words,
  ) => _mutate(
    '写入系统词典',
    () => ref
        .read(systemDictionaryProvider)
        .install(
          preview,
          words,
          (done, total) => state = DictionaryTask(
            '已写入 $done / $total 条',
            fraction: done / total,
          ),
        ),
  );

  Future<DictionaryUpdatePlan> reviewUpdate(ImportPreview preview) =>
      _run('正在比较词库', () => ref.read(dictionaryUpdaterProvider).review(preview));

  Future<void> applyUpdate(
    ImportPreview preview,
    DictionaryUpdatePlan plan, {
    required bool removeObsolete,
  }) => _mutate(
    '应用词库更新',
    () => ref
        .read(dictionaryUpdaterProvider)
        .apply(
          preview,
          plan,
          removeObsolete: removeObsolete,
          progress: _updateProgress,
        ),
  );

  Future<void> undoUpdate(String id) => _mutate(
    '回退词库更新',
    () => ref.read(dictionaryUpdaterProvider).undo(id, _updateProgress),
  );

  void _updateProgress(int done, int total) =>
      state = DictionaryTask('已处理 $done / $total 条', fraction: done / total);

  Future<int> uninstall(Set<String> groups) => _mutate(
    '卸载词库',
    () => ref.read(systemDictionaryProvider).uninstall(groups),
  );

  Future<int> deleteWords(Set<int> words) => _mutate(
    '删除词条',
    () => ref.read(systemDictionaryProvider).deleteWords(words),
  );

  Future<void> saveWord(TableEntryData word) =>
      _mutate('保存词条', () => ref.read(systemDictionaryProvider).save(word));

  Future<int> setLocale(List<TableEntryData> words, String? locale) => _mutate(
    '更新语言',
    () => ref.read(systemDictionaryProvider).setLocale(words, locale),
  );

  Future<void> clearCache() =>
      _run('清理下载缓存', () => ref.read(dictionaryFilesProvider).clearCache());

  Future<T> _mutate<T>(String message, Future<T> Function() action) =>
      _run(message, () async {
        try {
          return await action();
        } finally {
          ref.invalidate(userWordsProvider);
          ref.invalidate(installedDictionariesProvider);
        }
      });

  Future<T> _run<T>(
    String message,
    Future<T> Function() action, {
    bool canCancel = false,
  }) async {
    if (state != null) throw StateError('正在处理另一项词库操作。');
    state = DictionaryTask(message, canCancel: canCancel);
    try {
      return await action();
    } finally {
      state = null;
    }
  }
}
