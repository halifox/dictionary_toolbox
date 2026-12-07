import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as path;
import 'package:yaml/yaml.dart';

import '../../generated/dictionary_api.g.dart';
import '../../models/ime_format.dart';
import '../../models/parse_result.dart';
import '../base/text_parser.dart';

class RimeParser extends TextParser {
  RimeParser({this.locale = 'zh_CN'}) : super(ImeFormat.rime);

  final String? locale;

  @override
  Encoding get encoding => utf8;

  @override
  Future<ParseResult> parseFile(String filePath) async {
    final watch = Stopwatch()..start();
    final root = path.dirname(filePath);
    final entries = <TableEntryData>[];
    final visited = <String>{};

    Future<void> load(String file) async {
      if (!visited.add(path.basename(file))) return;
      final document = await File(file).readAsString();
      final header = _readHeader(document);
      entries.addAll(_rows(document, header));
      for (final table in header.tables) {
        if (!RegExp(r'^[\w.-]+$').hasMatch(table) || table == '..') {
          throw FormatException('不支持的 Rime 子表名：$table');
        }
        final child = File(path.join(root, '$table.dict.yaml'));
        if (!await child.exists()) {
          throw FormatException('缺少 Rime 子表：$table.dict.yaml');
        }
        await load(child.path);
      }
    }

    await load(filePath);
    final weighted = _normalizeWeights(entries);
    return ParseResult(
      entries: weighted,
      format: format,
      totalCount: entries.length,
      parseTime: watch.elapsed,
    );
  }

  @override
  Future<List<TableEntryData>> parseText(String content) async {
    final header = _readHeader(content);
    return _normalizeWeights(_rows(content, header));
  }

  List<String> importedTables(String document) => _readHeader(document).tables;

  List<TableEntryData> parseSnapshot(String content) {
    final entries = <TableEntryData>[];
    for (final (index, line) in const LineSplitter().convert(content).indexed) {
      final clean = line.trim();
      if (clean.isEmpty ||
          clean.startsWith('#') ||
          clean.startsWith('\uFEFF#')) {
        continue;
      }
      final columns = line.split('\t');
      if (columns.length < 3) {
        throw FormatException('Rime 用户词库快照第 ${index + 1} 行格式无效。');
      }
      final code = columns[0].trim();
      final word = columns[1].trim();
      final commits = RegExp(r'(?:^|\s)c=(-?\d+)(?:\s|$)')
          .firstMatch(columns[2])
          ?.group(1);
      final weight = int.tryParse(commits ?? '');
      if (word.isEmpty || code.isEmpty || weight == null) {
        throw FormatException('Rime 用户词库快照第 ${index + 1} 行缺少编码、词语或使用次数。');
      }
      if (weight < 0) continue;
      entries.add(
        TableEntryData(
          word: word,
          shortcut: normalizeCode(code),
          locale: locale,
          frequency: weight,
          originalCode: code,
          originalWeight: commits,
        ),
      );
    }
    return _normalizeWeights(entries);
  }

  _RimeHeader _readHeader(String document) {
    final start = RegExp(
      r'^---[ \t]*\r?$',
      multiLine: true,
    ).firstMatch(document);
    final end = RegExp(
      r'^\.\.\.[ \t]*\r?$',
      multiLine: true,
    ).allMatches(document, start?.end ?? 0).firstOrNull;
    if (start == null || end == null) {
      throw const FormatException('文件中没有有效的 Rime 词典元数据。');
    }
    final yaml = loadYaml(document.substring(start.end, end.start));
    if (yaml is! YamlMap || yaml['name'] is! String) {
      throw const FormatException('Rime 词典缺少名称。');
    }
    final columns =
        (yaml['columns'] as YamlList?)?.cast<String>() ??
        const ['text', 'code', 'weight'];
    final word = columns.indexOf('text');
    if (word < 0) throw const FormatException('Rime 词典缺少 text 列。');
    return _RimeHeader(
      end.end,
      word,
      columns.indexOf('code'),
      columns.indexOf('weight'),
      (yaml['import_tables'] as YamlList?)?.cast<String>() ?? const [],
    );
  }

  List<TableEntryData> _rows(String document, _RimeHeader header) {
    return [
      for (final line in const LineSplitter().convert(
        document.substring(header.end),
      ))
        if (_row(line, header) case final TableEntryData entry) entry,
    ];
  }

  TableEntryData? _row(String line, _RimeHeader header) {
    if (line.trim().isEmpty || line.trimLeft().startsWith('#')) return null;
    final parts = line.split('\t');
    String? field(int index) =>
        index >= 0 && index < parts.length ? parts[index].trim() : null;
    final word = field(header.word);
    if (word == null || word.isEmpty) return null;
    final code = field(header.code);
    final originalWeight = field(header.weight);
    final weight = double.tryParse(originalWeight ?? '');
    return TableEntryData(
      word: word,
      shortcut: code == null ? null : normalizeCode(code),
      frequency: weight != null && weight.isFinite ? weight.round() : null,
      locale: locale,
      originalCode: code == null || code.isEmpty ? null : code,
      originalWeight: originalWeight == null || originalWeight.isEmpty
          ? null
          : originalWeight,
    );
  }

  List<TableEntryData> _normalizeWeights(List<TableEntryData> entries) {
    var maximum = 0;
    for (final entry in entries) {
      maximum = math.max(entry.frequency ?? 0, maximum);
    }
    if (maximum <= 255) return entries;
    final bound = math.log(maximum + 1);
    return [
      for (final entry in entries)
        TableEntryData(
          word: entry.word,
          shortcut: entry.shortcut,
          locale: entry.locale,
          originalCode: entry.originalCode,
          originalWeight: entry.originalWeight,
          frequency: entry.frequency == null
              ? null
              : 1 +
                    (254 * math.log(math.max(entry.frequency!, 0) + 1) / bound)
                        .round(),
        ),
    ];
  }

  static String normalizeCode(String code) {
    const tones = 'āáǎàēéěèīíǐìōóǒòūúǔùǖǘǚǜńňǹḿ';
    const plain = 'aaaaeeeeiiiioooouuuuüüüünnnm';
    final buffer = StringBuffer();
    for (final point in code.runes) {
      final char = String.fromCharCode(point);
      final index = tones.indexOf(char);
      buffer.write(index < 0 ? char : plain[index]);
    }
    return buffer.toString().replaceAll(RegExp(r' +'), "'");
  }

  @override
  TableEntryData? parseLine(String line) =>
      _row(line, const _RimeHeader(0, 0, 1, 2, []));

  @override
  Future<bool> canParse(String filePath) async =>
      filePath.toLowerCase().endsWith('.yaml');
}

class _RimeHeader {
  const _RimeHeader(this.end, this.word, this.code, this.weight, this.tables);

  final int end;
  final int word;
  final int code;
  final int weight;
  final List<String> tables;
}
