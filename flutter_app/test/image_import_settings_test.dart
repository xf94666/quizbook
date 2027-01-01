import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/data/storage/image_processor.dart';
import 'package:slipbook/state/settings_controller.dart';

/// B5 图片导入画质的设置项：默认压缩、切换后跨启动保留。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('没设置过时默认压缩（图片只是看一眼，不该按原图存）', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsController(prefs);

    expect(settings.imageImportQuality, ImageImportQuality.compress);
  });

  test('改成原图后重新启动仍然读回原图', () async {
    SharedPreferences.setMockInitialValues({});
    final first = SettingsController(await SharedPreferences.getInstance());
    await first.setImageImportQuality(ImageImportQuality.original);

    final second = SettingsController(await SharedPreferences.getInstance());
    expect(second.imageImportQuality, ImageImportQuality.original);
  });

  test('存了无法识别的值时回退到压缩，不崩也不丢设置', () async {
    SharedPreferences.setMockInitialValues({'image_import_quality.v1': '???'});
    final prefs = await SharedPreferences.getInstance();
    final settings = SettingsController(prefs);

    expect(settings.imageImportQuality, ImageImportQuality.compress);
  });
}