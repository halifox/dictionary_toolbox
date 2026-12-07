<div align="center">

<img src="android/app/src/main/res/mipmap-xxxhdpi/ic_launcher.png" alt="词库工具箱应用图标" width="112" />

# Dictionary Toolbox · 词库工具箱

在 Android 上查找、整理和转换输入法词库。

[![Development checks](https://github.com/halifox/dictionary_toolbox/actions/workflows/checks.yml/badge.svg)](https://github.com/halifox/dictionary_toolbox/actions/workflows/checks.yml)
[![Android APK](https://img.shields.io/badge/Android-APK-3DDC84)](https://github.com/halifox/dictionary_toolbox/releases/latest)
[![GPL-3.0](https://img.shields.io/badge/license-GPL--3.0-lightgrey)](LICENSE)

[功能](#功能概览) · [预览](#界面预览) · [安装](#安装) · [使用](#使用说明与限制) · [构建](#从源码运行与构建) · [隐私](#数据与隐私)

</div>

---

## 功能概览

- **在线词库** · 浏览和收藏搜狗、百度、Pyim、Rime、万象专题、五笔等词库，添加自定义链接或订阅，查看下载状态和词条预览。在线词库从上游地址按需下载。
- **导入和转换** · 批量选择文件，也可以从 Android 分享菜单接收文件。支持搜狗 SCEL、百度、QQ、Gboard ZIP、Rime 多文件词表与用户词库快照等格式。CSV／TSV 可手动映射词条、编码、词频和语言列。
- **面向输入法导出** · 按目标选择写入 Android 系统个人词典，或导出 Gboard ZIP、Rime YAML、Fcitx5 拼音文本。Rime 导出可保留原始编码和权重。
- **词条和分组管理** · 搜索、筛选、增删和批量编辑词条，管理已导入的词库分组，或离线编辑草稿并导出。
- **更新和回退** · 比较新旧词库中的新增、改码、改权重和移除项，预览差异、选择变更并回退最近一次更新。
- **备份和恢复** · 保存本机词条、分组、收藏和订阅。可单独导出词库来源设置，也可用 4.x 备份恢复选中的数据。

## 界面预览

<p align="center">
  <a href="screenshot/catalog.webp"><img src="screenshot/catalog.webp" width="31%" alt="在线词库中心" /></a>
  <a href="screenshot/import.webp"><img src="screenshot/import.webp" width="31%" alt="导入和转换" /></a>
  <a href="screenshot/library.webp"><img src="screenshot/library.webp" width="31%" alt="词库管理" /></a>
</p>

## 安装

支持 Android 7.0 及以上版本。

1. 在 [GitHub Releases](https://github.com/halifox/dictionary_toolbox/releases/latest) 下载最新版 `Dictionary-Toolbox-<版本>.apk`，也可下载 `SHA256SUMS` 校验文件。
2. 在 Android 打开 APK，按系统提示允许当前来源安装应用。
3. **4.x 是独立应用，包名为 `com.halifox.dictionarytoolbox`，使用独立发布签名。** 它可以和 PureDict 3.x 同时安装。4.x 不迁移 3.x 的应用数据，也不兼容 3.x 的专用备份和 TSV。

### 校验安装包

在下载目录运行 `sha256sum -c SHA256SUMS`。如需检查来源，用 Android SDK 的 `apksigner verify --print-certs` 检查 APK，发布证书 SHA-256 为：

```text
f7524db1f228c9e90cfeac53680b9c19b588f554a63d6fbc6b02a805d63e29cd
```

## 使用说明与限制

- **导入 Android 个人词典** · 按应用提示在系统设置启用「词库工具箱」的输入法服务，再从词库中心或本地文件进入预览，选定词条后写入。是否采用系统个人词典由当前键盘决定。
- **转换为其他词库格式** · 在预览中选择目标键盘。Gboard 从其个人词典设置导入 ZIP。Rime 将 YAML 放入用户目录、在使用的词表加入 `dictionary_toolbox` 后重新部署。Fcitx5 拼音导入仅支持具有有效全拼编码的词条。
- **管理在线词库** · 下载前可查看上游来源。已导入的在线词库可从「来源更新」检查变化，并在预览里选择要应用的更新。
- **恢复 4.x 备份** · 在「我的词库」创建备份。恢复前先预览备份内容并确认要恢复的词条或来源设置。备份文件可在 Android 词库管理之外离线保存。

## 从源码运行与构建

使用 Flutter **3.50.1**、JDK **21**、Android SDK Platform **36**。GitHub Actions 使用相同版本。

```bash
flutter pub get --enforce-lockfile
flutter analyze --no-pub
flutter test --no-pub
flutter run -d <Android 设备 ID>
flutter build apk --debug
```

Android 桥接由 Pigeon 生成。修改 `pigeons/dictionary_api.dart` 后运行：

```bash
dart run pigeon --input pigeons/dictionary_api.dart
```

正式构建需要指向 Android 发布密钥的 `TOOLBOX_ANDROID_KEYSTORE`，以及 `TOOLBOX_ANDROID_STORE_PASSWORD`、`TOOLBOX_ANDROID_KEY_ALIAS`、`TOOLBOX_ANDROID_KEY_PASSWORD`。使用自己的证书时，构建产物以该证书签名。

```bash
flutter build apk --release
```

### GitHub CI/CD

[Development checks](.github/workflows/checks.yml) 在 PR 和 `master` 上运行静态分析和测试。[Release Android APK](.github/workflows/release.yml) 在 `pubspec.yaml` 的版本变更进入 `master` 后构建对应提交。版本如 `4.0.0`，Android `versionCode` 使用主线提交计数。工作流校验包名、版本、证书和下载文件的校验和后发布 APK。发布失败可在 `master` 上重新运行对应工作流。

Actions 通过仓库 secrets 读取 `TOOLBOX_ANDROID_KEYSTORE_BASE64` 和三个签名字段。公开证书指纹配置在仓库变量 `TOOLBOX_ANDROID_CERT_SHA256`。

## 数据与隐私

- 词条、草稿、导入记录和词库设置在设备上处理。应用启用 Android 个人词典权限后，会读取系统中已有的词条。
- 词库下载与订阅更新直接访问对应的上游地址。项目仓库保存目录信息，词库正文保留在上游。
- 手动导出的备份可能包含私人词条和订阅链接，应按个人文件保存。

## 许可与致谢

代码按 [GPL-3.0](LICENSE) 发布。感谢 [PureDict](https://github.com/halifox/dictionary_toolbox/tree/3.0.1)、[imewlconverter](https://github.com/studyzy/imewlconverter) 和各个在线词库的维护者。上游词库的许可由各自项目发布。
