import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siabsen/core/leave_date_range_picker.dart';

void main() {
  testWidgets(
    'leave calendar colors weekends and holidays and saves selected range',
    (tester) async {
      DateTimeRange? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  result = await Navigator.of(context).push<DateTimeRange>(
                    MaterialPageRoute(
                      builder: (_) => LeaveDateRangePicker(
                        initialRange: DateTimeRange(
                          start: DateTime(2026, 12, 21),
                          end: DateTime(2026, 12, 21),
                        ),
                        firstDate: DateTime(2026, 12, 1),
                        lastDate: DateTime(2027, 1, 31),
                        holidays: const [
                          {
                            'date': '2026-12-24',
                            'name': 'Cuti bersama nasional',
                          },
                          {'date': '2026-12-25', 'name': 'Hari Raya Natal'},
                        ],
                      ),
                    ),
                  );
                },
                child: const Text('Buka'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Buka'));
      await tester.pumpAndSettle();
      Color? color(String date, String day) => tester
          .widget<Text>(
            find.descendant(
              of: find.byKey(ValueKey('leave-day-$date')),
              matching: find.text(day),
            ),
          )
          .style
          ?.color;
      expect(color('2026-12-26', '26'), const Color(0xff285aaa));
      expect(color('2026-12-27', '27'), const Color(0xffb4233a));
      expect(color('2026-12-24', '24'), const Color(0xffb4233a));
      expect(color('2026-12-25', '25'), const Color(0xffb4233a));
      await tester.tap(find.byKey(const ValueKey('leave-day-2026-12-24')));
      await tester.pumpAndSettle();
      expect(color('2026-12-24', '24'), const Color(0xffb4233a));
      await tester.tap(find.byKey(const ValueKey('leave-day-2026-12-26')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Simpan'));
      await tester.pumpAndSettle();
      expect(result?.start, DateTime(2026, 12, 24));
      expect(result?.end, DateTime(2026, 12, 26));
      expect(tester.takeException(), isNull);
    },
  );
}
