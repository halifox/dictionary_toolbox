# PureDict

PureDict 是 Android 输入法词库工具。可以从上游下载词库，预览和筛选词条，写入 Android 系统个人词典，或者转换成另一种格式。

## 使用

- **词库中心**按来源和类别浏览词库，也可以搜索词库名或条目样例。应用保存目录和下载地址，词库文件从上游按需下载。内置入口包含搜狗、百度、Rime、万象拼音、雾凇拼音、Pyim 和清华 THUOCL。
  「Pyim 分类」保留艺术、文化、经济、地质、历史、生活、自然、人物、科学、社会、体育和科技 12 类，按需从 Debian Sources 下载 [libpinyin 2.8.1 原始词表](https://github.com/libpinyin/libpinyin/releases/tag/2.8.1)。
  还可从上游下载地名、名人、多音字、化学、药品等 [万象专题词库](https://github.com/amzxyz/rime-wanxiang-data) 和 [五笔 98 Unicode 码表](https://github.com/yanhuacuo/98wubi-tables)。
- **导入转换**接收一个或多个文件，也支持输入 HTTPS 词库文件地址。扩展名可以识别 SCEL、BDICT、Rime YAML、Gboard ZIP 等格式。同为 TXT 的不同码表可手动选择解析器。导入 Rime 多文件词库时，同时选中主表和它引用的子表，或选择 Rime 格式后导入 ZIP。
- **词库预览**支持按词语、编码筛选以及批量选择。在「目标键盘」选择写入 Android 系统词典、导出 Gboard ZIP 或导出 Rime YAML。预览右上角也可导出 PureDict JSON 和通用 TSV。
- **在线词库更新**刷新已安装词库后，预览新增、编码变化、词频变化和上游移除。默认保留上游已移除的词条，可在确认前选择同步移除。系统已存在的个人词条、共享词条及后续个人修改会受到保护。
- **我的词库**支持新增和修改词条、批量改语言、导出或删除选中项，以及卸载导入分组。已安装词库详情可回退最近一次更新。清理下载缓存只会清理下载的文件。
- **备份与恢复**使用 PureDict JSON，保留词条、快捷码、语言、词频和安装分组。恢复采用合并方式，保留设备上已有词条。建议用这个格式换机或保留完整信息。

写入 Android 系统个人词典前，需要在 Android 输入法设置中启用 PureDict。启用后仍然可以使用原本的键盘。独立维护个人词典的输入法需要在自身设置中导入对应格式。例如，可以将 PureDict 导出的 ZIP 导入 Gboard 的「个人词典」。

## 开发

项目使用 Flutter 3.47+、Material 3 Expressive、手写 `hooks_riverpod` 和 Pigeon。Android 构建使用 JDK 17 或兼容版本。

```sh
flutter pub get
flutter analyze
flutter test
flutter run
flutter build apk
```

调整 Flutter 和 Android 的桥接接口时，运行：

```sh
dart run pigeon --input pigeons/dictionary_api.dart
```

Android 集成测试需要专用模拟器，安装并启用该模拟器上的 PureDict 输入法后运行：

```sh
flutter drive -d <模拟器设备ID> --no-dds \
  --driver=integration_test/driver.dart \
  --target=integration_test/android_dictionary_test.dart
```

把上面的目标换成 `integration_test/dictionary_updates_test.dart` 可验证差异更新和回退，换成 `integration_test/additional_sources_test.dart` 可从目录逐份验证新增外链。追加 `--dart-define=PUREDICT_FULL_SOURCE_IMPORT=true` 后会全量写入及读回，适用于空白的专用模拟器。

要用实际下载的原始词库文件复验解析，可以把样本放在项目之外，然后运行：

```sh
PUREDICT_UPSTREAM_SAMPLES=/path/to/samples flutter test test/dictionary_workflows_test.dart
```

## 来源与许可

各在线词库在详情页提供上游链接。词库数据遵循原发布者的许可。项目许可见 [GPL-3.0](LICENSE)。格式解析参考 [深蓝词库转换](https://github.com/studyzy/imewlconverter)。
