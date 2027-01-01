import 'package:flutter_test/flutter_test.dart';
import 'package:slipbook/features/calendar/calendar_page.dart';

void main() {
  test('日历热度按相对最大值分 0–4 档，不显示具体条数', () {
    expect(calendarHeatLevel(0, 10), 0);
    expect(calendarHeatLevel(1, 10), 1);
    expect(calendarHeatLevel(2, 10), 1);
    expect(calendarHeatLevel(3, 10), 2);
    expect(calendarHeatLevel(5, 10), 2);
    expect(calendarHeatLevel(6, 10), 3);
    expect(calendarHeatLevel(10, 10), 4);
    expect(calendarHeatLevel(12, 10), 4);
    expect(calendarHeatLevel(0, 0), 0);
  });

  test('同一色系从无记录到最深一级逐渐加深', () {
    final colors = [for (var level = 0; level <= 4; level++) calendarHeatColor(level)];
    expect(colors.toSet().length, 5);
    for (var i = 1; i < colors.length; i++) {
      expect(colors[i], isNot(equals(colors[i - 1])));
    }
  });
}