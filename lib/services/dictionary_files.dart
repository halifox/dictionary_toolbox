import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_source.dart';
import '../models/dictionary_words.dart';
import '../models/ime_format.dart';
import '../models/online_library.dart';
import '../parsers/parser_factory.dart';
import '../parsers/text/rime_parser.dart';
import 'dictionary_exchange.dart';

typedef FileProgress = void Function(String message, double? fraction);

const _maximumBytes = 64 * 1024 * 1024;

class ImportFile {
  const ImportFile(this.name, this.path);

  final String name;
  final String path;
}

class DictionaryFiles {
  static const _downloadCancelled = FormatException('下载已取消。');
  void Function()? _abortRequest;
  bool _cancelled = false;

  void cancelDownload() {
    _cancelled = true;
    _abortRequest?.call();
  }

  Future<ImportPreview> fetch(
    DictionarySource source,
    FileProgress progress, {
    bool refresh = false,
  }) async {
    _cancelled = false;
    final cache = await _cacheDirectory();
    final cacheId = source.version == null
        ? source.id
        : '${source.id}:${source.version}';
    final key = sha256.convert(utf8.encode(cacheId)).toString();
    final directory = Directory(path.join(cache.path, key));
    await directory.create(recursive: true);
    final files = <ImportFile>[];
    try {
      for (final (index, url) in source.files.indexed) {
        final uri = Uri.parse(url);
        final filename = uri.pathSegments.lastOrNull ?? '';
        final name =
            filename.isEmpty ||
                filename == '.' ||
                filename == '..' ||
                filename.contains('/') ||
                filename.contains('\\')
            ? 'dictionary'
            : filename;
        final target = File(path.join(directory.path, 'file-$index'));
        if (refresh || !await target.exists()) {
          await _download(uri, target, (received, total) {
            progress(
              '下载 ${index + 1}/${source.files.length} · ${(received / 1024).round()} KB',
              total == null
                  ? null
                  : (index + received / total) / source.files.length,
            );
          });
        }
        files.add(ImportFile(name, target.path));
      }
      if (_cancelled) throw _downloadCancelled;
      progress('正在解析词库', null);
      final preview = await parse(
        files,
        source.format,
        locale: source.locale,
        title: source.title,
        sourceId: source.id,
      );
      if (preview.failures.isNotEmpty) {
        throw FormatException(preview.failures.join('\n'));
      }
      return preview;
    } on Object {
      if (await directory.exists()) await directory.delete(recursive: true);
      if (_cancelled) throw _downloadCancelled;
      rethrow;
    }
  }

  Future<void> _download(
    Uri uri,
    File target,
    void Function(int received, int? total) onProgress,
  ) async {
    try {
      await _downloadOnce(uri, target, onProgress);
    } on Object catch (error) {
      if (_cancelled ||
          (error is! HandshakeException &&
              error is! SocketException &&
              error is! http.ClientException &&
              error is! TimeoutException)) {
        rethrow;
      }
      await _downloadOnce(uri, target, onProgress);
    }
  }

  Future<void> _downloadOnce(
    Uri uri,
    File target,
    void Function(int received, int? total) onProgress,
  ) async {
    if (uri.scheme != 'https' || !uri.hasAuthority || uri.userInfo.isNotEmpty) {
      throw const FormatException('请输入有效的 HTTPS 词库链接。');
    }
    if (_cancelled) throw _downloadCancelled;
    final client = http.Client();
    final cancellation = Completer<http.StreamedResponse>();
    _abortRequest = () {
      if (cancellation.isCompleted) return;
      cancellation.completeError(_downloadCancelled);
      client.close();
    };
    final temporary = File('${target.path}.part');
    try {
      final response = await Future.any([
        cancellation.future,
        client
            .send(
              http.Request('GET', uri)..headers['accept-encoding'] = 'identity',
            )
            .timeout(const Duration(seconds: 25)),
      ]);
      if (response.statusCode != 200) {
        throw HttpException('词库来源返回 HTTP ${response.statusCode}', uri: uri);
      }
      if (response.headers['content-type']?.contains('text/html') ?? false) {
        throw const FormatException('这个链接返回了网页，请使用词库文件的下载地址。');
      }
      final total = response.contentLength;
      if (total != null && total > _maximumBytes) {
        throw const FormatException('单个词库文件超过 64 MB。');
      }
      var received = 0;
      var reported = 0;
      final sink = temporary.openWrite();
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 25),
        )) {
          if (_cancelled) throw _downloadCancelled;
          received += chunk.length;
          if (received > _maximumBytes) {
            throw const FormatException('单个词库文件超过 64 MB。');
          }
          sink.add(chunk);
          if (received - reported >= 64 * 1024) {
            reported = received;
            onProgress(received, total);
          }
        }
      } finally {
        await sink.close();
      }
      if (_cancelled) throw _downloadCancelled;
      if (received == 0 || (total != null && total != received)) {
        throw const FormatException('下载文件为空或长度不完整。');
      }
      await temporary.rename(target.path);
    } finally {
      _abortRequest = null;
      client.close();
      if (await temporary.exists()) await temporary.delete();
    }
  }

  Future<ImportPreview> parse(
    List<ImportFile> files,
    ImeFormat fallback, {
    String? locale,
    String? title,
    String? sourceId,
  }) => Isolate.run(() => _parse(files, fallback, locale, title, sourceId));

  Future<void> clearCache() async {
    final cache = await _cacheDirectory();
    if (await cache.exists()) await cache.delete(recursive: true);
  }

  Future<Directory> _cacheDirectory() async => Directory(
    path.join((await getTemporaryDirectory()).path, 'dictionary-downloads'),
  );
}

Future<ImportPreview> _parse(
  List<ImportFile> files,
  ImeFormat fallback,
  String? locale,
  String? title,
  String? sourceId,
) async {
  final label =
      title ??
      (files.length == 1 ? files.first.name : '批量导入（${files.length} 个文件）');
  final exchange = DictionaryExchange();
  final entries = <TableEntryData>[];
  final failures = <String>[];
  final groups = <String, BackupGroup>{};
  var isBackup = false;
  var onlineBackup = const OnlineLibrary();
  final workspace = await Directory.systemTemp.createTemp(
    'dictionary-toolbox-import-',
  );
  try {
    final inputFiles = <(ImportFile, ImeFormat)>[];
    final rimeFolder = Directory(path.join(workspace.path, 'rime'));
    for (final file in files) {
      try {
        final input = File(file.path);
        if (await input.length() > _maximumBytes) {
          throw const FormatException('单个词库文件超过 64 MB。');
        }
        var format = _format(file.name, fallback);
        if (format == ImeFormat.unknown ||
            path.extension(file.name) == '.tsv') {
          final prefix = await input
              .openRead(0, DictionaryExchange.tsvHeader.length)
              .expand((bytes) => bytes)
              .toList();
          if (String.fromCharCodes(prefix) == DictionaryExchange.tsvHeader) {
            format = ImeFormat.exchange;
          }
        }
        if (format == ImeFormat.rime) {
          await rimeFolder.create(recursive: true);
          if (file.name.toLowerCase().endsWith('.zip')) {
            inputFiles.addAll(await _extractRime(input, rimeFolder));
            continue;
          }
          final name = path.basename(file.name);
          final target = path.join(rimeFolder.path, name);
          if (await File(target).exists()) {
            throw FormatException('存在同名 Rime 文件：$name');
          }
          await input.copy(target);
          inputFiles.add((ImportFile(name, target), format));
        } else {
          inputFiles.add((file, format));
        }
      } on Object catch (error) {
        failures.add('${file.name} · $error');
      }
    }

    final referencedRimeTables = <String>{};
    for (final (file, format) in inputFiles) {
      if (format == ImeFormat.rime) {
        final content = await File(file.path).readAsString();
        try {
          final imports = RimeParser(locale: locale).importedTables(content);
          referencedRimeTables.addAll(imports.map((name) => '$name.dict.yaml'));
        } on FormatException {
          // Report the parsing error with its filename in the main pass below.
        }
      }
    }
    final roots = inputFiles
        .where(
          (item) =>
              item.$2 != ImeFormat.rime ||
              !referencedRimeTables.contains(item.$1.name),
        )
        .toList();
    for (final (file, format) in roots.isEmpty ? inputFiles : roots) {
      try {
        switch (format) {
          case ImeFormat.exchange:
            final content = await File(file.path).readAsString();
            if (file.name.toLowerCase().endsWith('.json')) {
              final backup = exchange.readBackup(content, label);
              entries.addAll(backup.sourceRows);
              isBackup = true;
              onlineBackup = onlineBackup.merge(backup.onlineBackup);
              for (final entry in backup.groups.entries) {
                groups.update(
                  entry.key,
                  (previous) => previous.merge(entry.value),
                  ifAbsent: () => entry.value,
                );
              }
            } else {
              entries.addAll(exchange.readTsv(content));
            }
          case ImeFormat.wordFrequency:
            entries.addAll(await _readWordFrequency(File(file.path), locale));
          case ImeFormat.rime:
            final parsed = await RimeParser(locale: locale ?? 'zh_CN')
                .parseFile(file.path);
            entries.addAll(parsed.entries);
          case ImeFormat.rimeUserDb:
            entries.addAll(
              RimeParser(locale: locale ?? 'zh_CN')
                  .parseSnapshot(await File(file.path).readAsString()),
            );
          case ImeFormat.unknown:
            throw const FormatException('请为这个文件选择词库格式。');
          default:
            final parsed = await ParserFactory.createParserByFormat(format)
                .parseFile(file.path);
            entries.addAll(parsed.entries);
        }
      } on Object catch (error) {
        failures.add('${file.name} · $error');
      }
    }

    if (entries.isEmpty && !onlineBackup.hasSources) {
      throw FormatException(
        failures.isEmpty ? '文件未解析出词条。' : failures.join('\n'),
      );
    }
    return ImportPreview(
      title: label,
      sourceId: sourceId,
      entries: entries,
      groups: groups,
      failures: failures,
      isBackup: isBackup,
      onlineBackup: onlineBackup,
    );
  } finally {
    await workspace.delete(recursive: true);
  }
}

Future<List<(ImportFile, ImeFormat)>> _extractRime(
  File file,
  Directory directory,
) async {
  final archive = ZipDecoder().decodeBytes(
    await file.readAsBytes(),
    verify: true,
  );
  final files = <(ImportFile, ImeFormat)>[];
  var total = 0;
  for (final entry in archive.files) {
    if (!entry.isFile || !entry.name.endsWith('.dict.yaml')) continue;
    total += entry.size;
    if (total > _maximumBytes) {
      throw const FormatException('解压后的 Rime 词库超过 64 MB。');
    }
    final name = path.basename(entry.name.replaceAll('\\', '/'));
    final target = File(path.join(directory.path, name));
    if (await target.exists()) throw FormatException('压缩包内词表重名：$name');
    await target.writeAsBytes(entry.content as List<int>);
    files.add((ImportFile(name, target.path), ImeFormat.rime));
  }
  if (files.isEmpty) throw const FormatException('ZIP 中没有 Rime 词表。');
  return files;
}

Future<List<TableEntryData>> _readWordFrequency(
  File file,
  String? locale,
) async {
  final input = await file.readAsString();
  final entries = <TableEntryData>[];
  for (final raw in const LineSplitter().convert(input)) {
    final line = raw.replaceFirst('\ufeff', '').trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final parts = line.split('\t');
    final value = parts.length > 1 ? int.tryParse(parts[1]) : null;
    if (parts.length > 1 && value == null) continue;
    var frequency = 128;
    if (value != null && value > 0) {
      frequency = (value.bitLength * 12).clamp(1, 255);
    }
    entries.add(
      TableEntryData(
        word: parts.first,
        locale: locale ?? 'zh_CN',
        frequency: frequency,
      ),
    );
  }
  return entries;
}

ImeFormat _format(String name, ImeFormat fallback) {
  if (name.toLowerCase().endsWith('.userdb.txt')) return ImeFormat.rimeUserDb;
  final extension = path.extension(name).toLowerCase();
  return switch (extension) {
    '.scel' =>
      fallback == ImeFormat.sougouWubi ? fallback : ImeFormat.sougouScel,
    '.qpyd' => ImeFormat.qqQpyd,
    '.qcel' => ImeFormat.qqQcel,
    '.bdict' => ImeFormat.baiduBdict,
    '.bcd' => ImeFormat.baiduBcd,
    '.ld2' => ImeFormat.lingoesLd2,
    '.uwl' => ImeFormat.ziguangUwl,
    '.yaml' => ImeFormat.rime,
    '.json' => ImeFormat.exchange,
    '.zip' => fallback == ImeFormat.rime ? fallback : ImeFormat.gboard,
    '.table' || '.pyim' => ImeFormat.pyimTable,
    '.plist' => ImeFormat.macOsPlist,
    '.xml' => ImeFormat.microsoftPinyin2010,
    _ => fallback,
  };
}
