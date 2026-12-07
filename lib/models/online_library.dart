import 'dictionary_source.dart';

enum SourceStatus {
  available('下载及解析成功'),
  changed('有差异'),
  current('词条一致'),
  failed('检查失败');

  const SourceStatus(this.label);
  final String label;
}

class SourceCheck {
  const SourceCheck(this.status, this.time, this.detail);
  final SourceStatus status;
  final DateTime time;
  final String detail;

  factory SourceCheck.fromJson(List<dynamic> value) => SourceCheck(
    SourceStatus.values.byName(value[0] as String),
    DateTime.parse(value[1] as String),
    value[2] as String,
  );

  List<String> toJson() => [status.name, time.toIso8601String(), detail];
}

class OnlineLibrary {
  const OnlineLibrary({
    this.favorites = const {},
    this.subscriptions = const [],
    this.checks = const {},
  });

  final Set<String> favorites;
  final List<DictionarySource> subscriptions;
  final Map<String, SourceCheck> checks;
  bool get hasSources => favorites.isNotEmpty || subscriptions.isNotEmpty;

  OnlineLibrary copyWith({
    Set<String>? favorites,
    List<DictionarySource>? subscriptions,
    Map<String, SourceCheck>? checks,
  }) => OnlineLibrary(
    favorites: favorites ?? this.favorites,
    subscriptions: subscriptions ?? this.subscriptions,
    checks: checks ?? this.checks,
  );

  OnlineLibrary merge(OnlineLibrary backup) {
    final subscriptionsById = {
      for (final source in backup.subscriptions) source.id: source,
      for (final source in subscriptions) source.id: source,
    };
    return copyWith(
      favorites: {...favorites, ...backup.favorites},
      subscriptions: subscriptionsById.values.toList(),
    );
  }

  factory OnlineLibrary.fromJson(Map<String, dynamic> value) => OnlineLibrary(
    favorites: (value['favorites'] as List? ?? const []).cast<String>().toSet(),
    subscriptions: [
      for (final entry in value['subscriptions'] as List? ?? const [])
        DictionarySource.fromJson(entry as Map<String, dynamic>),
    ],
    checks: {
      for (final entry
          in (value['checks'] as Map<String, dynamic>? ?? const {}).entries)
        entry.key: SourceCheck.fromJson(entry.value as List),
    },
  );

  Map<String, dynamic> toJson({bool includeChecks = true}) => {
    'favorites': favorites.toList(),
    'subscriptions': subscriptions.map((source) => source.toJson()).toList(),
    if (includeChecks)
      'checks': checks.map((id, check) => MapEntry(id, check.toJson())),
  };
}
