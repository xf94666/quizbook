import 'package:material_ui/material_ui.dart';

import '../../app_scope.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../data/models/entry.dart';
import '../../state/entries_controller.dart';
import '../entries/entry_detail_page.dart';

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late DateTime _month;
  late DateTime _selected;
  Set<String> _filterCategories = <String>{};
  Set<String> _filterTags = <String>{};

  bool get _filterActive =>
      _filterCategories.isNotEmpty || _filterTags.isNotEmpty;

  bool _matchesFilter(Entry entry) {
    if (_filterCategories.isNotEmpty &&
        !_filterCategories.contains(entry.category)) {
      return false;
    }
    if (_filterTags.isNotEmpty && !_filterTags.every(entry.tags.contains)) {
      return false;
    }
    return true;
  }

  void _clearFilter() {
    if (!_filterActive) return;
    setState(() {
      _filterCategories = <String>{};
      _filterTags = <String>{};
    });
  }

  void _toggleFilterCategory(String value) {
    setState(() {
      final next = {..._filterCategories};
      if (!next.add(value)) next.remove(value);
      _filterCategories = next;
    });
  }

  void _toggleFilterTag(String value) {
    setState(() {
      final next = {..._filterTags};
      if (!next.add(value)) next.remove(value);
      _filterTags = next;
    });
  }

  Future<void> _openFilter(EntriesController controller) async {
    final result = await showModalBottomSheet<_CalendarFilterResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _CalendarFilterSheet(
        categories: controller.categories,
        tags: controller.tags,
        selectedCategories: _filterCategories,
        selectedTags: _filterTags,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _filterCategories = result.categories;
      _filterTags = result.tags;
    });
  }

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
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 900 ? 1100 : 760),
            child: ListenableBuilder(
              listenable: controller,
              builder: (context, _) {
                final byDay = <String, List<Entry>>{};
                for (final entry in controller.all.where(_matchesFilter)) {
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
                        Expanded(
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
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                    _buildFilterBar(controller),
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
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Text(
                          '${selectedEntries.length} 条',
                          style: TextStyle(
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
                      _EmptyDay(filtered: _filterActive)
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

  Widget _buildFilterBar(EntriesController controller) {
    final categories = controller.quickCategories;
    final tags = controller.tags;
    if (categories.isEmpty && tags.isEmpty) return const SizedBox.shrink();
    final leading = categories.take(4).toList();
    final shown = <String>[
      ...leading,
      ..._filterCategories.where((category) => !leading.contains(category)),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: SizedBox(
        height: 36,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            _CalendarPill(
              label: '全部',
              selected: !_filterActive,
              onTap: _clearFilter,
            ),
            for (final category in shown) ...[
              const SizedBox(width: 7),
              _CalendarPill(
                label: category,
                selected: _filterCategories.contains(category),
                onTap: () => _toggleFilterCategory(category),
              ),
            ],
            for (final tag in _filterTags) ...[
              const SizedBox(width: 7),
              _CalendarPill(
                label: '#$tag',
                selected: true,
                onTap: () => _toggleFilterTag(tag),
              ),
            ],
            const SizedBox(width: 7),
            _CalendarMorePill(
              active: _filterActive,
              count: _filterCategories.length + _filterTags.length,
              onTap: () => _openFilter(controller),
            ),
          ],
        ),
      ),
    );
  }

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
    var maxCount = 0;
    for (final count in counts.values) {
      if (count > maxCount) maxCount = count;
    }
    return Container(
      padding: EdgeInsets.fromLTRB(10, 8, 10, 14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.line),
        boxShadow: [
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
                  style: TextStyle(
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
                      style: TextStyle(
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
                maxCount: maxCount,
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

/// 日历热力档位：0（无记录，最浅）+ 1–4（按当月最大条数相对分 4 档）。
int calendarHeatLevel(int count, int maxCount) {
  if (count <= 0 || maxCount <= 0) return 0;
  final level = ((count / maxCount) * 4).ceil();
  return level.clamp(1, 4);
}

/// 圆形热力图配色：只按相对热度给同一个色系由浅到深的颜色。
Color calendarHeatColor(int level) {
  if (level <= 0) return AppColors.line.withValues(alpha: 0.7);
  final t = ((level - 1) / 3).clamp(0.0, 1.0);
  return Color.lerp(AppColors.accentSoft, AppColors.accentDeep, t)!;
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.count,
    required this.maxCount,
    required this.selected,
    required this.today,
    required this.onTap,
  });

  final DateTime day;
  final int count;
  final int maxCount;
  final bool selected;
  final bool today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final level = calendarHeatLevel(count, maxCount);
    final fill = calendarHeatColor(level);
    final textColor = fill.computeLuminance() < 0.35
        ? Colors.white
        : const Color(0xFF22303A);
    return Center(
      child: Semantics(
        button: true,
        selected: selected,
        label: '${day.month}月${day.day}日，$count 条记录',
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: Container(
              key: ValueKey('calendar-day-${dateKey(day)}'),
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: selected
                    ? Border.all(color: AppColors.accentDeep, width: 2.5)
                    : today
                    ? Border.all(color: AppColors.accent, width: 2)
                    : null,
              ),
              child: Text(
                '${day.day}',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: selected || today
                      ? FontWeight.w700
                      : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ),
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
    final dot = AppColors.accent;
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
                        style: TextStyle(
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
                            Icon(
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
                              style: TextStyle(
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
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          if (entry.category.trim().isNotEmpty) ...[
                            Flexible(
                              child: Text(
                                entry.category,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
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
                              style: TextStyle(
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
  const _EmptyDay({this.filtered = false});

  final bool filtered;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 30),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.line),
      ),
      child: Column(
        children: [
          Icon(
            Icons.event_note_outlined,
            size: 26,
            color: AppColors.muted,
          ),
          const SizedBox(height: 8),
          Text(
            filtered ? '这一天没有符合筛选的条目' : '这一天没有改动',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _CalendarFilterResult {
  const _CalendarFilterResult({required this.categories, required this.tags});

  final Set<String> categories;
  final Set<String> tags;
}

class _CalendarFilterSheet extends StatefulWidget {
  const _CalendarFilterSheet({
    required this.categories,
    required this.tags,
    required this.selectedCategories,
    required this.selectedTags,
  });

  final List<String> categories;
  final List<String> tags;
  final Set<String> selectedCategories;
  final Set<String> selectedTags;

  @override
  State<_CalendarFilterSheet> createState() => _CalendarFilterSheetState();
}

class _CalendarFilterSheetState extends State<_CalendarFilterSheet> {
  late Set<String> _categories = {...widget.selectedCategories};
  late Set<String> _tags = {...widget.selectedTags};

  void _toggle(Set<String> target, String value) {
    setState(() {
      if (!target.add(value)) target.remove(value);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '筛选',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() {
                      _categories = <String>{};
                      _tags = <String>{};
                    }),
                    child: const Text('重置'),
                  ),
                ],
              ),
              Text(
                '按分类和标签筛选日历里的条目，可多选；只影响这一页的统计和列表。',
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
              const SizedBox(height: 18),
              _FilterSectionTitle(title: '分类', count: widget.categories.length),
              const SizedBox(height: 8),
              if (widget.categories.isEmpty)
                Text(
                  '还没有分类。',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.categories
                      .map(
                        (category) => _CalendarPill(
                          label: category,
                          selected: _categories.contains(category),
                          onTap: () => _toggle(_categories, category),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 20),
              _FilterSectionTitle(title: '标签', count: widget.tags.length),
              const SizedBox(height: 8),
              if (widget.tags.isEmpty)
                Text(
                  '还没有标签。',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                )
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.tags
                      .map(
                        (tag) => _CalendarPill(
                          label: '#$tag',
                          selected: _tags.contains(tag),
                          onTap: () => _toggle(_tags, tag),
                        ),
                      )
                      .toList(),
                ),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blueFill,
                    foregroundColor: AppColors.accentDeep,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: AppColors.blueBorder),
                    ),
                  ),
                  onPressed: () => Navigator.of(context).pop(
                    _CalendarFilterResult(
                      categories: {..._categories},
                      tags: {..._tags},
                    ),
                  ),
                  child: const Text('完成'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FilterSectionTitle extends StatelessWidget {
  const _FilterSectionTitle({required this.title, required this.count});

  final String title;
  final int count;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(width: 6),
        Text(
          '$count',
          style: TextStyle(fontSize: 11, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _CalendarPill extends StatelessWidget {
  const _CalendarPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: selected ? AppColors.blueFill2 : AppColors.card,
        shape: StadiumBorder(
          side: BorderSide(
            color: selected ? AppColors.blueBorder : AppColors.line,
          ),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: selected ? AppColors.accentDeep : AppColors.ink2,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CalendarMorePill extends StatelessWidget {
  const _CalendarMorePill({
    required this.active,
    required this.count,
    required this.onTap,
  });

  final bool active;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Tooltip(
        message: '更多筛选',
        child: Material(
          color: active ? AppColors.blueFill2 : AppColors.card,
          shape: StadiumBorder(
            side: BorderSide(
              color: active ? AppColors.blueBorder : AppColors.line,
            ),
          ),
          child: InkWell(
            customBorder: const StadiumBorder(),
            onTap: onTap,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  Icon(
                    Icons.tune,
                    size: 17,
                    color: active ? AppColors.accentDeep : AppColors.ink2,
                  ),
                  if (active)
                    Positioned(
                      right: 2,
                      top: 2,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.accentDeep,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$count',
                          style: TextStyle(
                            fontSize: 8,
                            height: 1.2,
                            fontWeight: FontWeight.w700,
                            color: AppColors.paper,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
