import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/installed_dictionary.dart';

class DictionaryStorage {
  static const _key = 'installed_dictionaries';

  Future<List<InstalledDictionary>> read() async {
    final preferences = await SharedPreferences.getInstance();
    final json = preferences.getString(_key);
    if (json == null) return [];
    return [
      for (final value in jsonDecode(json) as List)
        InstalledDictionary.fromJson(value as Map<String, dynamic>),
    ];
  }

  Future<void> write(List<InstalledDictionary> dictionaries) async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.setString(_key, jsonEncode(dictionaries))) {
      throw StateError('无法保存已安装词库。');
    }
  }
}
