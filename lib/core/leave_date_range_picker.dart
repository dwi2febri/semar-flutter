import 'package:flutter/material.dart';
import 'api.dart';
import 'ui.dart';

class LeaveDateRangePicker extends StatefulWidget {
  const LeaveDateRangePicker({
    super.key,
    required this.initialRange,
    required this.firstDate,
    required this.lastDate,
    required this.holidays,
  });
  final DateTimeRange initialRange;
  final DateTime firstDate;
  final DateTime lastDate;
  final List<Json> holidays;
  @override
  State<LeaveDateRangePicker> createState() => _LeaveDateRangePickerState();
}

class _LeaveDateRangePickerState extends State<LeaveDateRangePicker> {
  late DateTime start = DateUtils.dateOnly(widget.initialRange.start);
  late DateTime end = DateUtils.dateOnly(widget.initialRange.end);
  bool selectingEnd = false;
  late final firstMonth = DateTime(
    widget.firstDate.year,
    widget.firstDate.month,
  );
  late final controller = ScrollController(
    initialScrollOffset:
        ((start.year - firstMonth.year) * 12 + start.month - firstMonth.month) *
        320.0,
  );
  late final holidays = {
    for (final row in widget.holidays)
      if (row['date'] is String)
        (row['date'] as String).substring(0, 10):
            row['name']?.toString() ?? 'Hari libur',
  };
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void select(DateTime date) => setState(() {
    if (!selectingEnd || date.isBefore(start)) {
      start = date;
      end = date;
      selectingEnd = true;
    } else {
      end = date;
      selectingEnd = false;
    }
  });
  @override
  Widget build(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final accent = AppPalette.of(context).accent;
    final count =
        (widget.lastDate.year - firstMonth.year) * 12 +
        widget.lastDate.month -
        firstMonth.month +
        1;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Batal',
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text('Pilih tanggal cuti'),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context, DateTimeRange(start: start, end: end)),
            child: const Text('Simpan'),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Rentang yang dipilih',
                      style: TextStyle(color: muted),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${localizations.formatCompactDate(start)} - ${localizations.formatCompactDate(end)}',
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sabtu berwarna biru. Minggu, libur nasional dan cuti bersama berwarna merah.',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    Expanded(
                      child: Center(
                        child: Text(
                          const [
                            'Min',
                            'Sen',
                            'Sel',
                            'Rab',
                            'Kam',
                            'Jum',
                            'Sab',
                          ][i],
                          style: TextStyle(
                            color: i == 0
                                ? const Color(0xffb4233a)
                                : i == 6
                                ? const Color(0xff285aaa)
                                : navy,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  controller: controller,
                  itemExtent: 320,
                  itemCount: count,
                  itemBuilder: (context, index) {
                    final month = DateTime(
                      firstMonth.year,
                      firstMonth.month + index,
                    );
                    final offset = month.weekday % 7;
                    final days = DateUtils.getDaysInMonth(
                      month.year,
                      month.month,
                    );
                    return Column(
                      children: [
                        SizedBox(
                          height: 44,
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                              ),
                              child: Text(
                                localizations.formatMonthYear(month),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ),
                        GridView.builder(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 7,
                                mainAxisExtent: 44,
                              ),
                          itemCount: 42,
                          itemBuilder: (context, cell) {
                            final day = cell - offset + 1;
                            if (day < 1 || day > days) {
                              return const SizedBox.shrink();
                            }
                            final date = DateTime(month.year, month.month, day);
                            final key = dateKey(date);
                            final holiday = holidays[key];
                            final color =
                                holiday != null ||
                                    date.weekday == DateTime.sunday
                                ? const Color(0xffb4233a)
                                : date.weekday == DateTime.saturday
                                ? const Color(0xff285aaa)
                                : navy;
                            final selected =
                                DateUtils.isSameDay(date, start) ||
                                DateUtils.isSameDay(date, end);
                            final inRange =
                                !date.isBefore(start) && !date.isAfter(end);
                            final enabled =
                                !date.isBefore(widget.firstDate) &&
                                !date.isAfter(widget.lastDate);
                            return Tooltip(
                              message:
                                  holiday ?? localizations.formatFullDate(date),
                              child: Semantics(
                                selected: selected,
                                label: localizations.formatFullDate(date),
                                child: InkWell(
                                  key: ValueKey('leave-day-$key'),
                                  onTap: enabled ? () => select(date) : null,
                                  child: Container(
                                    margin: const EdgeInsets.all(2),
                                    alignment: Alignment.center,
                                    decoration: BoxDecoration(
                                      color: inRange
                                          ? accent.withValues(alpha: .09)
                                          : null,
                                      borderRadius: BorderRadius.circular(8),
                                      border: selected
                                          ? Border.all(color: accent, width: 2)
                                          : null,
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          '$day',
                                          style: TextStyle(
                                            color: enabled ? color : muted,
                                            fontWeight:
                                                selected || holiday != null
                                                ? FontWeight.w800
                                                : FontWeight.w500,
                                          ),
                                        ),
                                        if (holiday != null)
                                          Container(
                                            width: 4,
                                            height: 4,
                                            decoration: const BoxDecoration(
                                              color: Color(0xffb4233a),
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
