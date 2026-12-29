import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/storage/image_processor.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs) {
    _themeMode = _readThemeMode();
    _toolbarOrder = _prefs.getStringList(_toolbarOrderKey) ?? const [];
    _imageImportQuality = ImageImportQuality.fromStorage(
      _prefs.getString(_imageQualityKey),
    );
    _autoBackupIntervalHours = readAutoBackupInterval(_prefs);
    _bodyFontScale = normalizeBodyFontScale(
      _prefs.getDouble(_bodyFontScaleKey),
    );
  }

  static const String _themeKey = 'theme_mode';
  static const String _toolbarOrderKey = 'markdown_toolbar_order.v1';
  static const String _imageQualityKey = 'image_import_quality.v1';
  static const String _bodyFontScaleKey = 'body_font_scale.v1';
  static const String autoBackupIntervalKey = 'auto_backup.v1.interval_hours';

  /// 可选阅读字号倍率（B10：正文默认 16px 在手机上偏小）。
  static const List<double> bodyFontScaleOptions = [1.0, 1.15, 1.3];
  static const double defaultBodyFontScale = 1.0;

  static double normalizeBodyFontScale(Object? raw) {
    final value = switch (raw) {
      num v => v.toDouble(),
      String v => double.tryParse(v.trim()),
      _ => null,
    };
    for (final option in bodyFontScaleOptions) {
      if (value != null && (value - option).abs() < 0.001) return option;
    }
    return defaultBodyFontScale;
  }

  static String bodyFontScaleLabel(double scale) {
    final value = normalizeBodyFontScale(scale);
    if ((value - 1.3).abs() < 0.001) return '特大';
    if ((value - 1.15).abs() < 0.001) return '大号';
    return '标准';
  }

  /// 可选自动备份周期（小时）。24 即原来的“每天一次”。
  static const List<int> autoBackupIntervalOptions = [1, 3, 6, 12, 24];
  static const int defaultAutoBackupIntervalHours = 24;

  /// 把存储值/脏值归一成合法周期，认不出来的一律回到默认 24 小时。
  static int normalizeAutoBackupInterval(Object? raw) {
    final value = switch (raw) {
      int v => v,
      String v => int.tryParse(v.trim()),
      _ => null,
    };
    return autoBackupIntervalOptions.contains(value)
        ? value!
        : defaultAutoBackupIntervalHours;
  }

  /// 直接读存储里的周期（SessionController 只有 prefs，没有 SettingsController）。
  static int readAutoBackupInterval(SharedPreferences prefs) =>
      normalizeAutoBackupInterval(prefs.get(autoBackupIntervalKey));

  static String autoBackupIntervalLabel(int hours) {
    final value = normalizeAutoBackupInterval(hours);
    return value == 24 ? '每天' : '每 $value 小时';
  }

  final SharedPreferences _prefs;
  late ThemeMode _themeMode;
  late List<String> _toolbarOrder;
  late ImageImportQuality _imageImportQuality;
  late int _autoBackupIntervalHours;
  late double _bodyFontScale;

  ThemeMode get themeMode => _themeMode;
  List<String> get toolbarOrder => List.unmodifiable(_toolbarOrder);
  ImageImportQuality get imageImportQuality => _imageImportQuality;
  int get autoBackupIntervalHours => _autoBackupIntervalHours;
  double get bodyFontScale => _bodyFontScale;

  ThemeMode _readThemeMode() {
    final value = _prefs.getString(_themeKey);
    return switch (value) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _prefs.setString(_themeKey, switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    });
  }

  Future<void> setToolbarOrder(List<String> order) async {
    _toolbarOrder = [...order];
    notifyListeners();
    await _prefs.setStringList(_toolbarOrderKey, _toolbarOrder);
  }

  Future<void> setImageImportQuality(ImageImportQuality quality) async {
    if (_imageImportQuality == quality) return;
    _imageImportQuality = quality;
    notifyListeners();
    await _prefs.setString(_imageQualityKey, quality.storageValue);
  }

  Future<void> setAutoBackupIntervalHours(int hours) async {
    final next = normalizeAutoBackupInterval(hours);
    if (_autoBackupIntervalHours == next) return;
    _autoBackupIntervalHours = next;
    notifyListeners();
    await _prefs.setInt(autoBackupIntervalKey, next);
  }

  Future<void> setBodyFontScale(double scale) async {
    final next = normalizeBodyFontScale(scale);
    if ((_bodyFontScale - next).abs() < 0.001) return;
    _bodyFontScale = next;
    notifyListeners();
    await _prefs.setDouble(_bodyFontScaleKey, next);
  }
}