import 'dart:convert';

import '../../generated/dictionary_api.g.dart';
import '../../models/ime_format.dart';
import '../../models/table_entry.dart';
import '../base/text_parser.dart';

class PyimTableParser extends TextParser {
  PyimTableParser() : super(ImeFormat.pyimTable);

  @override
  Future<List<TableEntryData>> parseText(String content) async {
    final entries = <TableEntryData>[];
    for (final raw in const LineSplitter().convert(content)) {
      final line = raw.trim();
      if (line.isEmpty || line.startsWith(';') || line.startsWith('#')) {
        continue;
      }
      if (line.contains('\t')) {
        final entry = parseLine(line);
        if (entry != null) entries.add(entry);
        continue;
      }
      final fields = line.split(RegExp(r' +'));
      if (fields.length < 2 || !RegExp(r'^[a-z/-]+$').hasMatch(fields.first)) {
        continue;
      }
      final code = fields.first.replaceAll('-', "'");
      entries.addAll(
        fields
            .skip(1)
            .map(
              (word) =>
                  TableEntryData(word: word, shortcut: code, locale: 'zh_CN'),
            ),
      );
    }
    return entries;
  }

  @override
  TableEntryData? parseLine(String line) {
    try {
      return TableEntryDataExt.fromLine(line);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<bool> canParse(String filePath) async =>
      filePath.endsWith('.table') || filePath.endsWith('.pyim');
}
