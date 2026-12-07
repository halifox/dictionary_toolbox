import 'ime_format.dart';

enum InputScheme {
  pinyin('全拼'),
  shuangpin('双拼'),
  wubi('五笔'),
  cangjie('仓颉'),
  other('其他 / 未标注');

  const InputScheme(this.label);
  final String label;
}

class DictionarySource {
  const DictionarySource({
    required this.id,
    required this.title,
    required this.publisher,
    required this.category,
    required this.format,
    required this.files,
    required this.homepage,
    this.locale = 'zh_CN',
    this.description = '',
    this.license,
    this.updatedAt,
    this.version,
    this.scheme,
  });

  final String id;
  final String title;
  final String publisher;
  final String category;
  final ImeFormat format;
  final List<String> files;
  final String homepage;
  final String? locale;
  final String description;
  final String? license;
  final String? updatedAt;
  final String? version;
  final InputScheme? scheme;

  InputScheme get inputScheme {
    if (scheme != null) return scheme!;
    if (title.contains('双拼')) return InputScheme.shuangpin;
    if (title.contains('五笔') || id.contains('wubi')) return InputScheme.wubi;
    if (title.contains('仓颉') || id.contains('cangjie')) {
      return InputScheme.cangjie;
    }
    if (title.contains('拼音') ||
        publisher.contains('拼音') ||
        format == ImeFormat.sougouScel ||
        format == ImeFormat.baiduBdict ||
        id.startsWith('pyim-legacy:')) {
      return InputScheme.pinyin;
    }
    return InputScheme.other;
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'publisher': publisher,
    'category': category,
    'format': format.name,
    'files': files,
    'homepage': homepage,
    'locale': locale,
    'description': description,
    'scheme': scheme?.name,
  };

  factory DictionarySource.fromJson(Map<String, dynamic> value) =>
      DictionarySource(
        id: value['id'] as String,
        title: value['title'] as String,
        publisher: value['publisher'] as String,
        category: value['category'] as String,
        format: ImeFormat.values.byName(value['format'] as String),
        files: (value['files'] as List).cast<String>(),
        homepage: value['homepage'] as String,
        locale: value['locale'] as String?,
        description: (value['description'] as String?) ?? '',
        scheme: InputScheme.values
            .where((scheme) => scheme.name == value['scheme'])
            .firstOrNull,
      );
}
