import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/widgets/entry_more_menu.dart';

void main() {
  test('列表与详情共用同一动作顺序，编辑页按已有/新建区分', () {
    const full = [
      EntryMenuAction.pin,
      EntryMenuAction.edit,
      EntryMenuAction.share,
      EntryMenuAction.copy,
      EntryMenuAction.history,
      EntryMenuAction.openExternal,
      EntryMenuAction.delete,
    ];
    expect(
      entryMenuActions(
        page: EntryMenuPage.card,
        hasHistory: true,
        hasLinkedFiles: true,
      ),
      full,
    );
    expect(
      entryMenuActions(
        page: EntryMenuPage.detail,
        hasHistory: true,
        hasLinkedFiles: true,
      ),
      full,
    );
    expect(
      entryMenuActions(
        page: EntryMenuPage.editorExisting,
        hasHistory: true,
        hasLinkedFiles: true,
      ),
      [
        EntryMenuAction.pin,
        EntryMenuAction.share,
        EntryMenuAction.copy,
        EntryMenuAction.history,
        EntryMenuAction.openExternal,
        EntryMenuAction.saveTemplate,
        EntryMenuAction.delete,
      ],
    );
    expect(
      entryMenuActions(page: EntryMenuPage.editorNew),
      [
        EntryMenuAction.share,
        EntryMenuAction.copy,
        EntryMenuAction.pickTemplate,
        EntryMenuAction.saveTemplate,
      ],
    );
  });

  testWidgets('菜单按动作展开并回调，置顶文案随状态变化', (tester) async {
    final selected = <EntryMenuAction>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            actions: [
              EntryMoreMenu(
                pinned: true,
                actions: const [
                  EntryMenuAction.pin,
                  EntryMenuAction.copy,
                  EntryMenuAction.delete,
                ],
                onSelected: selected.add,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('取消置顶'), findsOneWidget);
    expect(find.text('复制全文'), findsOneWidget);
    expect(find.text('删除'), findsOneWidget);
    await tester.tap(find.text('复制全文'));
    await tester.pumpAndSettle();
    expect(selected, [EntryMenuAction.copy]);
  });
}