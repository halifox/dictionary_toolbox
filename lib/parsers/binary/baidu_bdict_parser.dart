import 'dart:developer' as developer;

import 'dart:typed_data';

import '../../models/ime_format.dart';
import '../../generated/dictionary_api.g.dart';
import '../../utils/encoding_helper.dart';
import '../../utils/binary_reader.dart';
import '../base/binary_parser.dart';

class BaiduBdictParser extends BinaryParser {
  static const List<String> shengmu = [
    'c',
    'd',
    'b',
    'f',
    'g',
    'h',
    'ch',
    'j',
    'k',
    'l',
    'm',
    'n',
    '',
    'p',
    'q',
    'r',
    's',
    't',
    'sh',
    'zh',
    'w',
    'x',
    'y',
    'z',
  ];

  static const List<String> yunmu = [
    'uang',
    'iang',
    'iong',
    'ang',
    'eng',
    'ian',
    'iao',
    'ing',
    'ong',
    'uai',
    'uan',
    'ai',
    'an',
    'ao',
    'ei',
    'en',
    'er',
    'ua',
    'ie',
    'in',
    'iu',
    'ou',
    'ia',
    'ue',
    'ui',
    'un',
    'uo',
    'a',
    'e',
    'i',
    'o',
    'u',
    'v',
  ];

  BaiduBdictParser() : super(ImeFormat.baiduBdict);

  @override
  Future<List<TableEntryData>> parseBinary(Uint8List bytes) async {
    final reader = BinaryReader(bytes);
    final entries = <TableEntryData>[];

    const wordsStart = 0x350;
    if (bytes.length < wordsStart + 4) {
      throw const FormatException('百度 BDICT 文件头不完整。');
    }
    reader.position = 0x60;
    final declaredEnd = reader.readInt32();
    final hasBaiduHeader = String.fromCharCodes(bytes.take(8)) == 'biptbdsw';
    if (declaredEnd < wordsStart && !hasBaiduHeader) {
      throw const FormatException('无法定位百度 BDICT 词条区。');
    }
    // Some upstream packages leave this field unset and end with a zero record.
    final endPosition = declaredEnd >= wordsStart
        ? declaredEnd.clamp(wordsStart, bytes.length)
        : bytes.length;
    reader.position = wordsStart;

    while (reader.position + 4 <= endPosition) {
      try {
        final entry = _parseWord(reader);
        if (entry != null && reader.position <= endPosition) {
          entries.add(entry);
        } else {
          break;
        }
      } catch (e) {
        developer.log('百度BDICT解析词条失败: $e');
        break;
      }
    }

    return entries;
  }

  TableEntryData? _parseWord(BinaryReader reader) {
    final length = reader.readInt32();

    if (length == 0 ||
        length > 1000 ||
        reader.position + length * 4 > reader.length) {
      return null;
    }

    final pinyinList = <String>[];
    for (int i = 0; i < length; i++) {
      final smIndex = reader.readByte();
      final ymIndex = reader.readByte();

      if (smIndex < shengmu.length && ymIndex < yunmu.length) {
        final pinyin = shengmu[smIndex] + yunmu[ymIndex];
        pinyinList.add(pinyin);
      } else {
        return null;
      }
    }

    if (reader.position + length * 2 > reader.length) {
      return null;
    }

    final wordBytes = reader.readBytes(length * 2);
    final word = EncodingHelper.utf16le.decode(wordBytes);

    return TableEntryData(
      word: word,
      shortcut: pinyinList.join("'"),
      frequency: 1,
      locale: 'zh_CN',
    );
  }

  @override
  Future<bool> canParse(String filePath) async {
    return filePath.toLowerCase().endsWith('.bdict');
  }
}
