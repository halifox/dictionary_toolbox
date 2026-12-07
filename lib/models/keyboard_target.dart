import '../services/dictionary_exchange.dart';

enum KeyboardTarget {
  android('Android 系统词典', null, '启用词库工具箱后写入 Android 系统个人词典，支持系统词典的键盘可读取。'),
  gboard(
    'Gboard',
    ExportFormat.gboard,
    '保存 ZIP 后，在 Gboard 设置的「词典 → 个人词典」中使用「导入」。',
  ),
  rime(
    'Rime',
    ExportFormat.rime,
    '保存 dictionary_toolbox.dict.yaml，将文件放入 Rime 用户目录，并在现用词表的 import_tables 加入 dictionary_toolbox 后重新部署。',
  ),
  fcitx(
    'Fcitx5 拼音',
    ExportFormat.fcitx,
    '保存 TXT 后，在 Fcitx5「拼音词库」中导入，或从文件管理器用 Fcitx5 打开。',
  );

  const KeyboardTarget(this.label, this.format, this.instructions);

  final String label;
  final ExportFormat? format;
  final String instructions;
}
