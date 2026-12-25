import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../entries/entry_detail_page.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _month;
  late DateTime _selected;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _month = DateTime(now.year, now.month);
    _selected = DateTime(now.year, now.month, now.day);
  }

  void _moveMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final now = DateTime.now();
    setState(() {
      _month = next;
      _selected = next.year == now.year && next.month == now.month
          ? DateTime(now.year, now.month, now.day)
          : DateTime(next.year, next.month, 1);
    });
  }

  void _goToday() {
    final now = DateTime.now();
    setState(() {
      _month = DateTime(now.year, now.month);
      _selected = DateTime(now.year, now.month, now.day);
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context).entries;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final byDay = <String, List<Entry>>{};
                for (final entry in controller.all) {
                  byDay
                      .putIfAbsent(dateKey(entry.updatedAt), () => [])
                      .add(entry);
                }
                for (final list in byDay.values) {
                  list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
                }
                final monthCount = byDay.entries
                    .where((item) => item.key.startsWith(_monthKey))
                    .fold<int>(0, (sum, item) => sum + item.value.length);
                final monthDays = byDay.entries
                    .where((item) => item.key.startsWith(_monthKey))
                    .length;
                final selectedEntries = byDay[dateKey(_selected)] ?? const [];
                return ListView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 40),
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        const Expanded(
                          child: Text(
                            '日历',
                            style: TextStyle(
                              fontSize: 30,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                              color: AppColors.ink,
                              letterSpacing: -0.7,
                            ),
                          ),
                        ),
                        Text(
                          '本月 $monthCount 条 · $monthDays 天有改动',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _MonthCard(
                      month: _month,
                      selected: _selected,
                      counts: {
                        for (final item in byDay.entries)
                          item.key: item.value.length,
                      },
                      onMoveMonth: _moveMonth,
                      onToday: _goToday,
                      onSelect: (day) => setState(() => _selected = day),
                    ),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Text(
                          _dayLabel(_selected),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '${selectedEntries.length} 条',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Expanded(child: Divider(height: 1)),
                      ],
                    ),
                    const SizedBox(height: 11),
                    if (selectedEntries.isEmpty)
                      const _EmptyDay()
                    else
                      for (final entry in selectedEntries)
                        _DayEntryTile(
                          entry: entry,
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  EntryDetailPage(entryId: entry.id),
                            ),
                          ),
                        ),
                    const SizedBox(height: 80),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  String get _monthKey =>
      '${_month.year}-${_month.month.toString().padLeft(2, '0')}';

  String _dayLabel(DateTime day) {
    const weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(day.year, day.month, day.day);
    final suffix = date == today ? ' · 今天' : '';
    return '${day.month}月${day.day}日 ${weekdays[day.weekday - 1]}$suffix';
  }
}

class _MonthCard extends StatelessWidget {
  const _MonthCard({
    required this.month,
    required this.selected,
    required this.counts,
    required this.onMoveMonth,
    required this.onToday,
    required this.onSelect,
  });

  final DateTime month;
  final DateTime selected;
  final Map<String, int> counts;
  final ValueChanged<int> onMoveMonth;
  final VoidCallback onToday;
  final ValueChanged<DateTime> onSelect;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(month.year, month.month);
    final leading = (first.weekday - 1) % 7;
    final days = DateTime(month.year, month.month + 1, 0).day;
    final cellCount = ((leading + days + 6) ~/ 7) * 7;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
        boxShadow: const [
          BoxShadow(
            color: AppColors.shadow,
            blurRadius: 18,
            offset: Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: '上个月',
                onPressed: () => onMoveMonth(-1),
                icon: const Icon(Icons.chevron_left, size: 21),
              ),
              Expanded(
                child: Text(
                  '${month.year}年${month.month}月',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
              ),
              TextButton(onPressed: onToday, child: const Text('今天')),
              IconButton(
                tooltip: '下个月',
                onPressed: () => onMoveMonth(1),
                icon: const Icon(Icons.chevron_right, size: 21),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              for (final label in const ['一', '二', '三', '四', '五', '六', '日'])
                Expanded(
                  child: Center(
                    child: Text(
                      label,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 7),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: cellCount,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: 48,
              crossAxisSpacing: 3,
              mainAxisSpacing: 3,
            ),
            itemBuilder: (context, index) {
              final dayNumber = index - leading + 1;
              if (dayNumber < 1 || dayNumber > days) {
                return const SizedBox.shrink();
              }
              final day = DateTime(month.year, month.month, dayNumber);
              final key = dateKey(day);
              return _DayCell(
                day: day,
                count: counts[key] ?? 0,
                selected: day == selected,
                today: day == today,
                onTap: () => onSelect(day),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.count,
    required this.selected,
    required this.today,
    required this.onTap,
  });

  final DateTime day;
  final int count;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.blueFill2 : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: today && !selected
                ? Border.all(color: AppColors.blueBorder)
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected || today
                      ? FontWeight.w700
                      : FontWeight.w400,
                  color: selected || today
                      ? AppColors.accentDeep
                      : AppColors.ink2,
                ),
              ),
              const SizedBox(height: 4),
              if (count > 0)
                Container(
                  constraints: const BoxConstraints(minWidth: 14),
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: selected
                        ? AppColors.accentDeep
                        : AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$count',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 9,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                      color: selected ? Colors.white : AppColors.accentDeep,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DayEntryTile extends StatelessWidget {
  const _DayEntryTile({required this.entry, required this.onTap});

  final Entry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (dot, badge) = switch (entry.kind) {
      EntryKind.note => (AppColors.accent, AppColors.accentSoft),
      EntryKind.paper => (AppColors.indigo, AppColors.indigoSoft),
      EntryKind.file => (AppColors.amber, AppColors.amberSoft),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Material(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 11, 12, 11),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 42,
                  child: Column(
                    children: [
                      Text(
                        formatTime(entry.updatedAt),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink2,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (entry.pinned) ...[
                            const Icon(
                              Icons.push_pin,
                              size: 12,
                              color: AppColors.accentDeep,
                            ),
                            const SizedBox(width: 4),
                          ],
                          Expanded(
                            child: Text(
                              entry.displayTitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (entry.snippet.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          entry.snippet,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: badge,
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              entry.kind.label,
                              style: TextStyle(fontSize: 9, color: dot),
                            ),
                          ),
                          if (entry.category.trim().isNotEmpty) ...[
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                entry.category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 10,
                                  color: AppColors.muted,
                                ),
                              ),
                            ),
                          ],
                          if (entry.history.length > 1) ...[
                            const SizedBox(width: 6),
                            Text(
                              '编辑 ${entry.history.length} 次',
                              style: const TextStyle(
                                fontSize: 10,
                                color: AppColors.muted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _EmptyDay extends StatelessWidget {
  const _EmptyDay();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 30),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: const Column(
        children: [
          Icon(Icons.event_note_outlined, size: 26, color: AppColors.muted),
          SizedBox(height: 8),
          Text(
            '这一天没有改动',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
