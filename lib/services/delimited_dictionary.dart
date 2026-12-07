import 'package:csv/csv.dart';

import '../generated/dictionary_api.g.dart';
import '../parsers/text/rime_parser.dart';

class DelimitedDictionary {
  DelimitedDictionary(String source, String delimiter)
    : cells = CsvToListConverter(
        fieldDelimiter: delimiter,
        eol: '\n',
        shouldParseNumbers: false,
        allowInvalid: false,
      ).convert(source.replaceAll('\r\n', '\n').replaceFirst('\uFEFF', ''));

  final List<List<dynamic>> cells;

  int get width =>
      cells.fold(0, (width, row) => row.length > width ? row.length : width);

  List<TableEntryData> mapColumns({
    required bool hasHeader,
    required int text,
    int? code,
    int? weight,
    int? locale,
  }) {
    final entries = <TableEntryData>[];
    for (final (index, row) in cells.indexed) {
      if (hasHeader && index == 0) continue;
      String? field(int? column) => column == null || column >= row.length
          ? null
          : (row[column] as String).trim();
      final word = field(text);
      if (word == null || word.isEmpty) continue;
      final originalCode = field(code);
      final rawWeight = field(weight);
      final number = double.tryParse(
        (rawWeight ?? '').replaceFirst(RegExp(r'%$'), ''),
      );
      if (rawWeight != null &&
          rawWeight.isNotEmpty &&
          (number == null || !number.isFinite)) {
        throw FormatException('第 ${index + 1} 行的权重无效。');
      }
      entries.add(
        TableEntryData(
          word: word,
          shortcut: originalCode == null
              ? null
              : RimeParser.normalizeCode(originalCode),
          originalCode: originalCode == '' ? null : originalCode,
          frequency: number?.round(),
          originalWeight: rawWeight == '' ? null : rawWeight,
          locale: field(locale) ?? 'zh_CN',
        ),
      );
    }
    return entries;
  }
}
