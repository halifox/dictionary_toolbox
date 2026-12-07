import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'features/catalog_page.dart';
import 'features/dictionary_ui.dart';
import 'features/import_page.dart';
import 'features/incoming_dictionary_share.dart';
import 'features/library_page.dart';
import 'providers/dictionary_providers.dart';
import 'theme/dictionary_theme.dart';

void main() => runApp(const ProviderScope(child: MyApp()));

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) => DynamicColorBuilder(
    builder: (light, dark) => MaterialApp(
      title: 'Dictionary Toolbox',
      locale: const Locale('zh'),
      supportedLocales: const [Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      debugShowCheckedModeBanner: false,
      theme: dictionaryTheme(Brightness.light, light),
      darkTheme: dictionaryTheme(Brightness.dark, dark),
      home: const IncomingDictionaryShare(child: _Home()),
    ),
  );
}

const _sections = [
  (
    label: '词库中心',
    icon: Icons.library_books_outlined,
    selected: Icons.library_books_rounded,
  ),
  (
    label: '导入转换',
    icon: Icons.swap_horiz_outlined,
    selected: Icons.swap_horiz_rounded,
  ),
  (
    label: '我的词库',
    icon: Icons.bookmarks_outlined,
    selected: Icons.bookmarks_rounded,
  ),
];

class _Home extends HookConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = useState(0);
    useEffect(() {
      final listener = AppLifecycleListener(
        onResume: () {
          ref.invalidate(imeStatusProvider);
          ref.invalidate(userWordsProvider);
        },
      );
      return listener.dispose;
    }, const []);

    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 760;
        final content = Column(
          children: [
            const DictionaryTaskBanner(),
            Expanded(
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 900),
                  child: IndexedStack(
                    index: index.value,
                    children: const [
                      CatalogPage(),
                      ImportPage(),
                      LibraryPage(),
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
        return Scaffold(
          appBar: AppBar(title: const Text('词库工具箱')),
          body: wide
              ? Row(
                  children: [
                    NavigationRail(
                      selectedIndex: index.value,
                      onDestinationSelected: (value) => index.value = value,
                      labelType: NavigationRailLabelType.all,
                      destinations: [
                        for (final section in _sections)
                          NavigationRailDestination(
                            icon: Icon(section.icon),
                            selectedIcon: Icon(section.selected),
                            label: Text(section.label),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: content),
                  ],
                )
              : content,
          bottomNavigationBar: wide
              ? null
              : NavigationBar(
                  selectedIndex: index.value,
                  onDestinationSelected: (value) => index.value = value,
                  destinations: [
                    for (final section in _sections)
                      NavigationDestination(
                        icon: Icon(section.icon),
                        selectedIcon: Icon(section.selected),
                        label: section.label,
                      ),
                  ],
                ),
        );
      },
    );
  }
}
