import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsController extends ChangeNotifier {
  SettingsController(this._prefs) {
    _themeMode = _readThemeMode();
    _toolbarOrder = _prefs.getStringList(_toolbarOrderKey) ?? const [];
  }

  static const String _themeKey = 'theme_mode';
  static const String _toolbarOrderKey = 'markdown_toolbar_order.v1';

  final SharedPreferences _prefs;
  late ThemeMode _themeMode;
  late List<String> _toolbarOrder;

  ThemeMode get themeMode => _themeMode;
  List<String> get toolbarOrder => List.unmodifiable(_toolbarOrder);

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
}
