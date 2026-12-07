import 'ime_format.dart';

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
    this.legacyCategory,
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
  final String? legacyCategory;
}
