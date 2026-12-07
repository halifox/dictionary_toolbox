import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/online_library.dart';

export '../models/online_library.dart';

class OnlineLibraryStore {
  static const _key = 'dictionary-online-library';
  Future<void> _pending = Future.value();

  Future<OnlineLibrary> read() async {
    final store = await SharedPreferences.getInstance();
    final content = store.getString(_key);
    return content == null
        ? const OnlineLibrary()
        : OnlineLibrary.fromJson(jsonDecode(content) as Map<String, dynamic>);
  }

  Future<OnlineLibrary> update(OnlineLibrary Function(OnlineLibrary) change) {
    final task = _pending.then((_) async {
      final result = change(await read());
      final store = await SharedPreferences.getInstance();
      if (!await store.setString(_key, jsonEncode(result.toJson()))) {
        await store.reload();
        throw StateError('无法保存在线词库设置。');
      }
      return result;
    });
    _pending = task.then<void>((_) {}, onError: (Object _) {});
    return task;
  }
}
