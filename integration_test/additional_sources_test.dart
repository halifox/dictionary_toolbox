import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:dictionary_toolbox/generated/dictionary_api.g.dart';
import 'package:dictionary_toolbox/models/dictionary_words.dart';
import 'package:dictionary_toolbox/services/dictionary_catalog.dart';
import 'package:dictionary_toolbox/services/dictionary_catalog_extensions.dart';
import 'package:dictionary_toolbox/services/dictionary_files.dart';
import 'package:dictionary_toolbox/services/dictionary_storage.dart';
import 'package:dictionary_toolbox/services/system_dictionary.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const staging = bool.fromEnvironment('PUREDICT_STAGING_SOURCES');
  const inspectAll = bool.fromEnvironment('PUREDICT_FULL_SOURCE_IMPORT');
  late final catalog = DictionaryCatalog().load();

  for (final candidate in additionalDictionarySources) {
    testWidgets('${candidate.title} downloads, parses and imports', (
      tester,
    ) async {
      final source = staging
          ? candidate
          : (await catalog).singleWhere((entry) => entry.id == candidate.id);
      final dictionary = SystemDictionary(DictionaryApi(), DictionaryStorage());
      final existing = {
        for (final row in await dictionary.words()) row.normalized().key,
      };
      final original = await DictionaryFiles().fetch(
        source,
        (_, _) {},
        refresh: true,
      );
      expect(original.failures, isEmpty);
      expect(original.words.length, greaterThan(100));
      expect(original.words.every((row) => row.shortcut != null), isTrue);

      final fresh = original.words
          .where((row) => !existing.contains(row.key))
          .toList();
      final pick = inspectAll
          ? fresh
          : [
              for (var index = 0; index < 100; index++)
                fresh[index * (fresh.length - 1) ~/ 99],
            ];
      final id = 'verification:${source.id}';
      final session = ImportPreview(
        title: source.title,
        sourceId: id,
        entries: pick,
      );
      try {
        final result = await dictionary.install(session, pick, (_, _) {});
        expect(result.inserted, pick.length);
        final actual = {
          for (final row in await dictionary.words())
            if (!existing.contains(row.normalized().key))
              row.normalized().key: row.normalized().frequency,
        };
        expect(actual.length, pick.length);
        expect(pick.every((row) => actual[row.key] == row.frequency), isTrue);
        debugPrint(
          'Verified ${source.title}: ${original.words.length} parsed, ${pick.length} installed and read back.',
        );
      } finally {
        expect(await dictionary.uninstall({id}), pick.length);
      }
    });
  }
}
