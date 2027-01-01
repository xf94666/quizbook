import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:slipbook/data/models/entry.dart';
import 'package:slipbook/features/entries/entry_card.dart';

Entry _entry({required String category}) {
  final now = DateTime(2026, 12, 26, 9);
  return Entry(
    id: 'e1',
    title: '标题',
    body: '正文',
    category: category,
    tags: const [],
    linkedFileIds: const [],
    createdAt: now,
    updatedAt: now,
    history: const [],
  );
}

Widget _card(Entry entry) {
  return MaterialApp(
    home: Scaffold(
      body: Center(
        child: SizedBox(
          width: 360,
          child: EntryCard(
            entry: entry,
            onTap: () {},
            onEdit: () {},
            onDelete: () {},
            onPin: () {},
            onShare: () {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('分类名长短不改变三个点按钮的右侧位置', (tester) async {
    await tester.pumpWidget(_card(_entry(category: '')));
    await tester.pump();
    final emptyX = tester.getCenter(find.byTooltip('更多')).dx;

    await tester.pumpWidget(_card(_entry(category: '一个非常非常长的分类名称')));
    await tester.pump();
    final longX = tester.getCenter(find.byTooltip('更多')).dx;

    expect((emptyX - longX).abs(), lessThan(1));
  });

  testWidgets('条目卡片三个点菜单包含分享', (tester) async {
    await tester.pumpWidget(_card(_entry(category: '数学')));
    await tester.pump();
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    expect(find.text('分享'), findsOneWidget);
  });
}
