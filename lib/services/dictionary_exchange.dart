import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../generated/dictionary_api.g.dart';
import '../models/dictionary_words.dart';
import '../models/installed_dictionary.dart';
import '../models/online_library.dart';

enum ExportFormat {
  backup('词库工具箱备份', 'json', 'application/json'),
  tsv('通用 TSV', 'tsv', 'text/tab-separated-values'),
  gboard('Gboard 个人词典', 'zip', 'application/zip'),
  rime('Rime 词表', 'dict.yaml', 'text/yaml'),
  fcitx('Fcitx5 拼音词库', 'txt', 'text/plain');

  const ExportFormat(this.label, this.extension, this.mimeType);

  final String label;
  final String extension;
  final String mimeType;
}

class DictionaryExchange {
  static const tsvHeader = '# Dictionary Toolbox TSV 1';
  static const _backupFormat = 'dictionary-toolbox-backup';
  static const _backupVersion = 1;

  Uint8List encode(
    List<TableEntryData> words,
    ExportFormat format, {
    List<InstalledDictionary> groups = const [],
    bool preserveOriginal = false,
    OnlineLibrary online = const OnlineLibrary(),
  }) {
    final content = switch (format) {
      ExportFormat.backup => _backup(words, groups, online),
      ExportFormat.tsv => _tsv(words),
      ExportFormat.gboard => _gboard(words),
      ExportFormat.rime => _rime(words, preserveOriginal),
      ExportFormat.fcitx => _fcitx(words),
    };
    final bytes = Uint8List.fromList(utf8.encode(content));
    if (format != ExportFormat.gboard) return bytes;
    final archive = Archive()
      ..addFile(ArchiveFile('dictionary.txt', bytes.length, bytes));
    return Uint8List.fromList(ZipEncoder().encode(archive)!);
  }

  String _backup(
    List<TableEntryData> words,
    List<InstalledDictionary> groups,
    OnlineLibrary online,
  ) {
    final indexById = {
      for (var index = 0; index < words.length; index++)
        if (words[index].id case final int id) id: index,
    };
    return jsonEncode({
      'format': _backupFormat,
      'version': _backupVersion,
      if (online.hasSources)
        'onlineSources': online.toJson(includeChecks: false),
      'words': [
        for (final entry in words)
          {
            'word': entry.word,
            'shortcut': entry.shortcut,
            'locale': entry.locale,
            'frequency': entry.frequency,
            if (entry.originalCode != null) 'originalCode': entry.originalCode,
            if (entry.originalWeight != null)
              'originalWeight': entry.originalWeight,
          },
      ],
      'groups': [
        for (final group in groups)
          {
            'id': group.id,
            'name': group.name,
            'indexes': [
              for (final id in group.wordIds)
                if (indexById[id] case final int index) index,
            ],
            'ownedIndexes': [
              for (final id in group.ownedIds)
                if (indexById[id] case final int index) index,
            ],
          },
      ],
    });
  }

  String _tsv(List<TableEntryData> words) => [
    tsvHeader,
    'word\tshortcut\tlocale\tfrequency',
    for (final entry in words)
      [
        entry.word,
        entry.shortcut ?? '',
        entry.locale ?? '',
        entry.frequency?.toString() ?? '',
      ].map(_escape).join('\t'),
  ].join('\n');

  String _gboard(List<TableEntryData> words) => [
    '# Gboard Dictionary version:1',
    for (final entry in words)
      [
        entry.shortcut ?? '',
        entry.word,
        (entry.locale ?? '').replaceAll('_', '-'),
      ].map(_singleLine).join('\t'),
  ].join('\n');

  String _rime(List<TableEntryData> words, bool preserveOriginal) => [
    '---',
    'name: dictionary_toolbox',
    'version: "1"',
    'sort: by_weight',
    'columns: [text, code, weight]',
    '...',
    for (final entry in words)
      [
        entry.word,
        (preserveOriginal ? entry.originalCode : null) ??
            entry.shortcut?.replaceAll("'", ' ') ??
            '',
        (preserveOriginal ? entry.originalWeight : null) ??
            (entry.frequency ?? 128).toString(),
      ].map(_singleLine).join('\t'),
  ].join('\n');

  static final _pinyin = RegExp(
    r'^(?:(?:zh|ch|sh|[bpmfdtnlgkhjqxrzcswy])?'
    r'(?:a|ai|an|ang|ao|e|ei|en|eng|er|o|ou|ong|i|ia|ian|iang|iao|ie|in|ing|iong|iu|'
    r'u|ua|uai|uan|uang|ue|ui|un|uo|ueng|v|ve|van|vn)|m|n|ng|hm|hng)$',
  );

  static String? fcitxCode(TableEntryData entry) {
    final code = entry.shortcut?.toLowerCase().replaceAll('ü', 'v');
    if (code == null || entry.word.contains(RegExp(r'\s'))) return null;
    return code.split("'").every(_pinyin.hasMatch) ? code : null;
  }

  String _fcitx(List<TableEntryData> words) {
    final rows = <String>[];
    for (final entry in words) {
      final code = fcitxCode(entry);
      if (code == null) throw const FormatException('Fcitx5 拼音词库需要全拼编码。');
      rows.add('${entry.word} $code 0');
    }
    return '${rows.join('\n')}\n';
  }

  String _singleLine(String value) =>
      value.replaceAll(RegExp(r'[\t\r\n]'), ' ');

  String _escape(String value) => value
      .replaceAll('\\', r'\\')
      .replaceAll('\t', r'\t')
      .replaceAll('\r', r'\r')
      .replaceAll('\n', r'\n');

  String _unescape(String value) => value.replaceAllMapped(
    RegExp(r'\\([trn\\])'),
    (match) => switch (match[1]) {
      't' => '\t',
      'r' => '\r',
      'n' => '\n',
      _ => '\\',
    },
  );

  ImportPreview readBackup(String content, String title) {
    final json = jsonDecode(content);
    if (json is! Map<String, dynamic> ||
        json['format'] != _backupFormat ||
        json['version'] != _backupVersion ||
        json['words'] is! List) {
      throw const FormatException('请选择词库工具箱 4.x 创建的备份。');
    }
    final rows = <TableEntryData>[];
    for (final value in json['words'] as List) {
      if (value is! Map<String, dynamic> ||
          value['word'] is! String ||
          (value['shortcut'] != null && value['shortcut'] is! String) ||
          (value['locale'] != null && value['locale'] is! String) ||
          (value['originalCode'] != null && value['originalCode'] is! String) ||
          (value['originalWeight'] != null &&
              value['originalWeight'] is! String) ||
          (value['frequency'] != null && value['frequency'] is! int)) {
        throw const FormatException('备份中有无法读取的词条。');
      }
      rows.add(
        TableEntryData(
          word: value['word'] as String,
          shortcut: value['shortcut'] as String?,
          locale: value['locale'] as String?,
          frequency: value['frequency'] as int?,
          originalCode: value['originalCode'] as String?,
          originalWeight: value['originalWeight'] as String?,
        ),
      );
    }
    Set<WordKey> readIndexes(List values) => {
      for (final index in values)
        if (index is int && index >= 0 && index < rows.length)
          rows[index].normalized().key
        else
          throw const FormatException('备份中的词库分组引用无效。'),
    };

    final groups = <String, BackupGroup>{};
    for (final value in (json['groups'] as List? ?? const [])) {
      if (value is! Map<String, dynamic> ||
          value['id'] is! String ||
          value['name'] is! String ||
          value['indexes'] is! List ||
          value['ownedIndexes'] is! List) {
        throw const FormatException('备份中的词库分组无效。');
      }
      final words = readIndexes(value['indexes'] as List);
      final owned = readIndexes(value['ownedIndexes'] as List)
          .intersection(words);
      final id = value['id'] as String;
      final group = BackupGroup(value['name'] as String, words, owned);
      groups.update(
        id,
        (previous) => previous.merge(group),
        ifAbsent: () => group,
      );
    }
    return ImportPreview(
      title: title,
      entries: rows,
      groups: groups,
      isBackup: true,
      onlineBackup: json['onlineSources'] == null
          ? const OnlineLibrary()
          : OnlineLibrary.fromJson(
              json['onlineSources'] as Map<String, dynamic>,
            ),
    );
  }

  List<TableEntryData> readTsv(String content) {
    final lines = const LineSplitter().convert(content);
    if (lines.firstOrNull != tsvHeader) {
      throw const FormatException('请选择词库工具箱导出的 TSV，普通文本可使用表格列映射。');
    }
    return [
      for (final (index, line) in lines.skip(2).indexed)
        if (line.isNotEmpty) _readTsvLine(line, index + 3),
    ];
  }

  TableEntryData _readTsvLine(String line, int lineNumber) {
    final fields = line.split('\t').map(_unescape).toList(growable: false);
    if (fields.length != 4) {
      throw FormatException('TSV 第 $lineNumber 行应包含 4 列。');
    }
    return TableEntryData(
      word: fields[0],
      shortcut: fields[1],
      locale: fields[2],
      frequency: int.tryParse(fields[3]),
    );
  }
}
