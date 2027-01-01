import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:slipbook/app_scope.dart';
import 'package:slipbook/core/theme/app_theme.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/data/repositories/entry_repository.dart';
import 'package:slipbook/features/me/me_page.dart';
import 'package:slipbook/features/update/update_page.dart';
import 'package:slipbook/state/draft_store.dart';
import 'package:slipbook/state/entries_controller.dart';
import 'package:slipbook/state/session_controller.dart';
import 'package:slipbook/state/settings_controller.dart';
import 'package:slipbook/state/update_controller.dart';

class _EmptyRepository implements EntryRepository {
  @override
  Future<void> deleteCategory(String name) async {}

  @override
  Future<void> deleteEntry(String id) async {}

  @override
  Future<void> deleteTag(String name) async {}

  @override
  Future<Entry?> getEntry(String id) async => null;

  @override
  Future<List<String>> listCategories() async => const [];

  @override
  Future<List<Entry>> listEntries() async => const [];

  @override
  Future<List<String>> listTags() async => const [];

  @override
  Future<List<Entry>> listTrash() async => const [];

  @override
  Future<void> purgeExpiredTrash({
    Duration keep = const Duration(days: 30),
  }) async {}

  @override
  Future<void> renameCategory(String from, String to) async {}

  @override
  Future<void> renameTag(String from, String to) async {}

  @override
  Future<void> restoreEntry(String id) async {}

  @override
  Future<void> saveCategory(String name) async {}

  @override
  Future<void> saveEntry(Entry entry) async {}

  @override
  Future<void> saveTag(String name) async {}

  @override
  Future<void> trashEntry(String id) async {}
}

class _TestHarness {
  late final EntriesController entries;
  late final SettingsController settings;
  late final DraftStore drafts;
  late final SessionController session;
  late final UpdateController updates;

  Future<void> init() async {
    SharedPreferences.setMockInitialValues({});
    final repository = _EmptyRepository();
    entries = EntriesController(repository);
    await entries.load();
    final preferences = await SharedPreferences.getInstance();
    settings = SettingsController(preferences);
    drafts = DraftStore(preferences);
    session = SessionController.test(
      preferences: preferences,
      entries: entries,
      repository: repository,
    );
    updates = UpdateController.forTest();
  }

  void dispose() {
    entries.dispose();
    settings.dispose();
    updates.dispose();
  }
}

void _setPhoneViewport(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Widget _wrap(_TestHarness harness, Widget home) {
  return AppScope(
    session: harness.session,
    settings: harness.settings,
    drafts: harness.drafts,
    updates: harness.updates,
    child: MaterialApp(theme: AppTheme.light, home: home),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('关于页的SlipBook行直接进检查更新，不再单独放一行检查更新', (tester) async {
    _setPhoneViewport(tester);
    final harness = _TestHarness();
    await harness.init();
    addTearDown(harness.dispose);

    await tester.pumpWidget(_wrap(harness, const MePage()));
    await tester.pump();
    expect(find.text('检查更新'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('SlipBook'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('SlipBook'));
    await tester.pumpAndSettle();

    expect(find.byType(UpdatePage), findsOneWidget);
  });

  testWidgets('检查更新进行中也始终显示可点的在浏览器查看', (tester) async {
    _setPhoneViewport(tester);
    final harness = _TestHarness();
    await harness.init();
    addTearDown(harness.dispose);
    harness.updates.checking = true;

    await tester.pumpWidget(_wrap(harness, const UpdatePage()));
    await tester.pump();

    expect(find.text('正在检查…'), findsOneWidget);
    expect(find.text('在浏览器查看'), findsOneWidget);
    final browserButton = tester.widget<TextButton>(
      find.widgetWithText(TextButton, '在浏览器查看'),
    );
    expect(browserButton.onPressed, isNotNull);
  });
}
