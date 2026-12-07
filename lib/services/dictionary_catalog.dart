import 'dart:convert';
import 'dart:isolate';

import 'package:flutter/services.dart';

import '../models/dictionary_source.dart';
import '../models/ime_format.dart';
import 'dictionary_catalog_extensions.dart';

class DictionaryCatalog {
  Future<List<DictionarySource>> load() async {
    final catalogs = await Future.wait([
      _loadIndex('sogou', '搜狗', ImeFormat.sougouScel),
      _loadIndex('baidu', '百度', ImeFormat.baiduBdict),
    ]);
    return [
      ..._openSources,
      ...additionalDictionarySources,
      ..._thuocl,
      ..._pyimCategorySources,
      ...catalogs.expand((items) => items),
    ];
  }

  Future<List<DictionarySource>> _loadIndex(
    String key,
    String publisher,
    ImeFormat format,
  ) async {
    final snapshot = await rootBundle.loadString('assets/$key.json');
    return Isolate.run(() => _parseIndex(snapshot, key, publisher, format));
  }
}

List<DictionarySource> _parseIndex(
  String snapshot,
  String key,
  String publisher,
  ImeFormat format,
) {
  final tree = jsonDecode(snapshot) as List;
  final sources = <DictionarySource>[];
  final seen = <String>{};

  void walk(List<dynamic> children, List<String> categories) {
    for (final value in children.whereType<Map<String, dynamic>>()) {
      final title = value['name'] as String?;
      if (title == null || title.isEmpty) continue;
      final nested = value['children'];
      if (nested is List) {
        walk(nested, [...categories, title]);
        continue;
      }
      final link = Uri.tryParse(value['download'] as String? ?? '');
      if (link == null || link.scheme != 'https' || link.host.isEmpty) {
        continue;
      }
      final externalId =
          link.queryParameters['id'] ??
          link.queryParameters['innerid'] ??
          link.toString();
      if (!seen.add(externalId)) continue;
      sources.add(
        DictionarySource(
          id: '$key:$externalId',
          title: title,
          publisher: publisher,
          category: categories.firstOrNull ?? '分类词库',
          format: format,
          files: [link.toString()],
          homepage: value['href'] as String? ?? link.toString(),
          description: [
            ...categories.skip(1),
            value['example'] as String? ?? '',
          ].where((part) => part.isNotEmpty).join(' · '),
          legacyCategory: key,
          updatedAt: value['time'] as String?,
        ),
      );
    }
  }

  walk(tree, const []);
  return sources;
}

const _github = 'https://raw.githubusercontent.com';
const _openSources = [
  DictionarySource(
    id: 'rime:pinyin-simp',
    title: '袖珍简化字拼音',
    publisher: 'Rime',
    category: '拼音',
    format: ImeFormat.rime,
    files: ['$_github/rime/rime-pinyin-simp/master/pinyin_simp.dict.yaml'],
    homepage: 'https://github.com/rime/rime-pinyin-simp',
    description: '基础简体字词，包含拼音编码和词频。',
    license: 'Apache-2.0',
  ),
  DictionarySource(
    id: 'rime:luna',
    title: '朙月拼音',
    publisher: 'Rime',
    category: '拼音',
    format: ImeFormat.rime,
    files: ['$_github/rime/rime-luna-pinyin/master/luna_pinyin.dict.yaml'],
    homepage: 'https://github.com/rime/rime-luna-pinyin',
    description: '繁体拼音字词与常用短语。',
    locale: 'zh_TW',
    license: 'LGPL-3.0',
  ),
  DictionarySource(
    id: 'rime:wubi86',
    title: '五笔字型 86',
    publisher: 'Rime',
    category: '形码',
    format: ImeFormat.rime,
    files: ['$_github/rime/rime-wubi/master/wubi86.dict.yaml'],
    homepage: 'https://github.com/rime/rime-wubi',
    description: '包含字词和五笔编码。',
    license: 'LGPL-3.0',
  ),
  DictionarySource(
    id: 'rime:cangjie5',
    title: '仓颉五代 · 基础与扩展',
    publisher: 'Rime',
    category: '形码',
    format: ImeFormat.rime,
    files: [
      '$_github/rime/rime-cangjie/master/cangjie5.base.dict.yaml',
      '$_github/rime/rime-cangjie/master/cangjie5.extended.dict.yaml',
    ],
    homepage: 'https://github.com/rime/rime-cangjie',
    description: '两份仓颉实体码表，保留词条和形码。',
    locale: 'zh_TW',
  ),
  DictionarySource(
    id: 'wanxiang:medical',
    title: '万象医学词库',
    publisher: '万象拼音',
    category: '医学',
    format: ImeFormat.rime,
    files: [
      '$_github/amzxyz/rime-wanxiang-data/wanxiang/dicts/yixue.dict.yaml',
    ],
    homepage: 'https://github.com/amzxyz/rime-wanxiang-data',
    description: '医学术语和临床词汇，包含拼音与权重。',
    license: 'CC BY 4.0',
  ),
  DictionarySource(
    id: 'rime-ice:base',
    title: '雾凇拼音 · 基础词表',
    publisher: '雾凇拼音',
    category: '拼音',
    format: ImeFormat.rime,
    files: ['$_github/iDvel/rime-ice/main/cn_dicts/base.dict.yaml'],
    homepage: 'https://github.com/iDvel/rime-ice',
    description: '简体字词、读音和权重。保留原始数据来源。',
    license: 'GPL-3.0（项目）',
  ),
  DictionarySource(
    id: 'pyim:base',
    title: 'Pyim 基础词库',
    publisher: 'Pyim',
    category: '拼音',
    format: ImeFormat.pyimTable,
    files: ['$_github/tumashu/pyim-basedict/master/pyim-basedict.pyim'],
    homepage: 'https://github.com/tumashu/pyim-basedict',
    description: 'Pyim 上游发布的基础拼音词表，由 libpinyin 数据整理。',
    license: 'GPL-3.0',
  ),
];

final _thuocl = [
  for (final entry in const {
    'IT': '信息技术',
    'medical': '医学',
    'law': '法律',
    'diming': '地名',
    'caijing': '财经',
    'food': '饮食',
    'car': '汽车',
    'chengyu': '成语',
    'animal': '动物',
    'lishimingren': '历史名人',
    'poem': '诗词',
  }.entries)
    DictionarySource(
      id: 'thuocl:${entry.key}',
      title: '清华开放中文词库 · ${entry.value}',
      publisher: 'THUOCL',
      category: entry.value,
      format: ImeFormat.wordFrequency,
      files: ['$_github/thunlp/THUOCL/master/data/THUOCL_${entry.key}.txt'],
      homepage: 'https://github.com/thunlp/THUOCL',
      description: '领域词条与文档频数，适合作为补充词表。',
      license: 'MIT',
    ),
];

const _libpinyinVersion = '2.8.1';
const _libpinyinTables =
    'https://sources.debian.org/data/main/libp/libpinyin/$_libpinyinVersion-1/data';

final _pyimCategorySources = [
  for (final entry in const {
    'art': '艺术',
    'culture': '文化',
    'economy': '经济',
    'geology': '地质',
    'history': '历史',
    'life': '生活',
    'nature': '自然',
    'people': '人物',
    'science': '科学',
    'society': '社会',
    'sport': '体育',
    'technology': '科技',
  }.entries)
    DictionarySource(
      id: 'pyim-legacy:${entry.key}',
      title: entry.value,
      publisher: 'Pyim 分类',
      category: entry.value,
      format: ImeFormat.pyimTable,
      files: ['$_libpinyinTables/${entry.key}.table'],
      homepage:
          'https://github.com/libpinyin/libpinyin/releases/tag/$_libpinyinVersion',
      description: 'libpinyin $_libpinyinVersion 原始分类词表，由 Debian Sources 提供。',
      version: _libpinyinVersion,
      legacyCategory: 'pyim',
    ),
];
