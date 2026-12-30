import '../core/api_image.dart';
import 'package:flutter/material.dart';
import '../core/api.dart';
import '../core/ui.dart';
import 'requests.dart' show RequestForm, requestNames;
import 'work_calendar.dart';

const _historyHolidayColor = Color(0xffaa5662);

class _AttendancePhoto extends StatefulWidget {
  final Api api;
  final String path;
  const _AttendancePhoto({super.key, required this.api, required this.path});

  @override
  State<_AttendancePhoto> createState() => _AttendancePhotoState();
}

class _AttendancePhotoState extends State<_AttendancePhoto> {
  Widget image(BoxFit fit) => ApiImage(
    api: widget.api,
    path: widget.path,
    fit: fit,
    semanticLabel: 'Foto absensi',
    fallback: const Center(
      child: Text('Foto belum dapat dibuka.', textAlign: TextAlign.center),
    ),
  );

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Perbesar foto absensi',
    child: InkWell(
      onTap: () => showDialog<void>(
        context: context,
        builder: (context) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: InteractiveViewer(child: image(BoxFit.contain)),
          ),
        ),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(width: 108, height: 126, child: image(BoxFit.cover)),
      ),
    ),
  );
}

class RecordsScreen extends StatelessWidget {
  final Session session;
  final String kind, title;
  const RecordsScreen({
    super.key,
    required this.session,
    required this.kind,
    required this.title,
  });
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: RecordsBody(session: session, kind: kind),
  );
}

class RecordsBody extends StatefulWidget {
  final int refreshVersion;
  final Session session;
  final String kind;
  const RecordsBody({
    super.key,
    required this.session,
    required this.kind,
    this.refreshVersion = 0,
  });
  @override
  State<RecordsBody> createState() => _RecordsBodyState();
}

class _RecordsBodyState extends State<RecordsBody> {
  late Future<List<Json>> future;
  late Future<Json> historySummary;
  late Future<({DateTime from, DateTime to})> historyRange;
  DateTime? selectedHistoryMonth;
  late Future<List<Json>> historyHolidays;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  AppPalette get palette => AppPalette.of(context);
  String search = '';
  bool unreadOnly = false;
  final expandedNotifications = <String>{};
  final readNotifications = <String>{};
  final markingNotifications = <String>{};
  Future<List<Json>>? notificationRequests;

  static final requestDecision = RegExp(
    r'^Pengajuan #(\d+) (approved|rejected|cancelled)\.$',
  );
  int filter = 0;
  @override
  void initState() {
    super.initState();
    final current = widget.session.wibNow;
    month = DateTime(current.year, current.month);
    load();
  }

  @override
  void didUpdateWidget(covariant RecordsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      load();
    }
  }

  void load() {
    if (widget.kind == 'calendar') return;
    if (widget.kind != 'history') {
      future = widget.session.api.list(widget.kind);
      return;
    }
    historyRange = loadHistoryRange();
    future = historyRange.then(loadHistory);
    historyHolidays = widget.session.api.list('calendar');
    historySummary = historyRange.then((period) {
      final from = dateKey(period.from);
      final to = dateKey(period.to);
      return from.compareTo(dateKey(widget.session.wibNow)) > 0
          ? {
              'data': const <String, int>{},
              'day_statuses': const <String, String>{},
            }
          : widget.session.api.send(
              'attendance/summary?from=$from&to=$to&include_dates=1',
            );
    });
  }

  Future<({DateTime from, DateTime to})> loadHistoryRange() async {
    final selected = selectedHistoryMonth;
    final query = selected == null
        ? ''
        : '?period_month=${dateKey(selected).substring(0, 7)}';
    final response = await widget.session.api.send('attendance/period$query');
    final period = response['data'] as Map;
    return (
      from: DateTime.parse(period['from'] as String),
      to: DateTime.parse(period['to'] as String),
    );
  }

  Future<List<Json>> loadHistory(({DateTime from, DateTime to}) period) async {
    final from = dateKey(period.from);
    final to = dateKey(period.to);
    if (from.compareTo(dateKey(widget.session.wibNow)) > 0) return [];
    final responses =
        await Future.wait([
          widget.session.api.list('attendance/history?from=$from&to=$to'),
          widget.session.api.list(
            'requests?type=izin&status=approved&from=$from&to=$to',
          ),
        ], eagerError: true).timeout(
          const Duration(seconds: 15),
          onTimeout: () =>
              throw ApiException('Riwayat belum dapat dimuat. Coba lagi.', 0),
        );
    final rows = <String, Json>{
      for (final row in responses[0])
        if (DateTime.tryParse('${row['work_date']}') case final date?)
          dateKey(date): {...row, 'work_date': dateKey(date)},
    };
    for (final request in responses[1]) {
      if (request['type'] != 'izin' || request['status'] != 'approved') {
        continue;
      }
      final start = DateTime.tryParse('${request['start_date']}');
      final end = DateTime.tryParse('${request['end_date']}');
      if (start == null || end == null) continue;
      final firstDay = dateKey(start);
      final lastApprovedDay = dateKey(end);
      for (
        var date = period.from;
        !date.isAfter(period.to);
        date = DateTime(date.year, date.month, date.day + 1)
      ) {
        final key = dateKey(date);
        if (key.compareTo(firstDay) < 0 || key.compareTo(lastApprovedDay) > 0) {
          continue;
        }
        final row = rows.putIfAbsent(
          key,
          () => {'work_date': key, 'status': 'izin'},
        );
        row['permission_label'] = 'Izin disetujui';
      }
    }
    return rows.values.toList();
  }

  Future<void> pickHistoryPeriod(DateTime initialMonth) async {
    final minYear = 2000;
    final maxYear = widget.session.wibNow.year + 2;
    var period = initialMonth;
    var choosingYear = false;
    final value = await showModalBottomSheet<DateTime>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, updateSheet) => SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Stack(
                alignment: Alignment.center,
                children: [
                  const Text(
                    'Pilih tanggal',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.pop(sheetContext, period),
                      child: const Text('Terapkan'),
                    ),
                  ),
                ],
              ),
              const Divider(color: mobileBorder),
              Row(
                children: [
                  TextButton(
                    onPressed: () =>
                        updateSheet(() => choosingYear = !choosingYear),
                    child: Row(
                      children: [
                        Text(
                          '${period.year}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const Icon(Icons.arrow_drop_down, size: 18),
                      ],
                    ),
                  ),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Tahun sebelumnya',
                    onPressed: period.year <= minYear
                        ? null
                        : () => updateSheet(
                            () => period = DateTime(
                              period.year - 1,
                              period.month,
                            ),
                          ),
                    icon: const Icon(Icons.chevron_left),
                  ),
                  IconButton(
                    tooltip: 'Tahun berikutnya',
                    onPressed: period.year >= maxYear
                        ? null
                        : () => updateSheet(
                            () => period = DateTime(
                              period.year + 1,
                              period.month,
                            ),
                          ),
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
              if (choosingYear)
                SizedBox(
                  height: 226,
                  child: YearPicker(
                    firstDate: DateTime(minYear),
                    lastDate: DateTime(maxYear, 12, 31),
                    selectedDate: period,
                    onChanged: (value) => updateSheet(() {
                      period = DateTime(value.year, period.month);
                      choosingYear = false;
                    }),
                  ),
                )
              else
                for (var first = 0; first < months.length; first += 4)
                  Row(
                    children: [
                      for (var index = first; index < first + 4; index++)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.all(3),
                            child: Semantics(
                              label: months[index],
                              selected: period.month == index + 1,
                              child: TextButton(
                                style: TextButton.styleFrom(
                                  backgroundColor: period.month == index + 1
                                      ? palette.blush
                                      : null,
                                  foregroundColor: period.month == index + 1
                                      ? palette.accent
                                      : navy,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  padding: EdgeInsets.zero,
                                ),
                                onPressed: () => updateSheet(
                                  () =>
                                      period = DateTime(period.year, index + 1),
                                ),
                                child: Text(months[index].substring(0, 3)),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
            ],
          ),
        ),
      ),
    );
    if (mounted && value != null && value != initialMonth) {
      setState(() {
        month = value;
        selectedHistoryMonth = value;
        load();
      });
    }
  }

  Widget historyPeriod() => FutureBuilder<({DateTime from, DateTime to})>(
    future: historyRange,
    builder: (context, snapshot) {
      final period = snapshot.data;
      final end = period?.to ?? month;
      return OutlinedButton(
        onPressed: period == null
            ? null
            : () => pickHistoryPeriod(DateTime(end.year, end.month)),
        style: OutlinedButton.styleFrom(
          foregroundColor: navy,
          side: const BorderSide(color: mobileBorder),
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.calendar_month_outlined,
              size: 20,
              color: palette.accent,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${months[end.month - 1]} ${end.year}'),
                  if (period != null)
                    Text(
                      '${period.from.day} ${months[period.from.month - 1]} ${period.from.year} – ${end.day} ${months[end.month - 1]} ${end.year}',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            Icon(Icons.expand_more, size: 18, color: palette.accent),
          ],
        ),
      );
    },
  );

  Widget summaryCard() => FutureBuilder<Json>(
    key: ValueKey(('attendance-summary', month)),
    future: historySummary,
    builder: (context, snapshot) {
      final data = snapshot.data?['data'];
      final dates = snapshot.data?['dates'];
      final statuses = snapshot.data?['day_statuses'];
      const dailyMetrics = {'attendance_days', 'cuti', 'sakit'};
      final datesByStatus = <String, List<String>>{};
      if (statuses is Map) {
        for (final entry in statuses.entries) {
          if (entry.key is String && dailyMetrics.contains(entry.value)) {
            (datesByStatus[entry.value] ??= []).add(entry.key as String);
          }
        }
      }
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12, bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 13),
        decoration: BoxDecoration(
          color: palette.blush,
          gradient: RadialGradient(
            center: Alignment.bottomRight,
            radius: 1,
            colors: [palette.accent.withValues(alpha: .13), palette.blush],
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            for (final metrics in const [
              [
                ('Kehadiran', 'attendance_days'),
                ('Absent', 'absent'),
                ('Late Clock In', 'late_clock_in'),
                ('Cuti', 'cuti'),
              ],
              [
                ('Early Clock Out', 'early_clock_out'),
                ('No Clock In', 'no_clock_in'),
                ('No Clock Out', 'no_clock_out'),
                ('Sakit', 'sakit'),
              ],
            ])
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (label, field) in metrics)
                      Builder(
                        builder: (context) {
                          final isDailyMetric = dailyMetrics.contains(field);
                          final statusDates =
                              datesByStatus[field] ?? const <String>[];
                          final count = isDailyMetric
                              ? (statuses is Map ? statusDates.length : null)
                              : (data is Map
                                    ? (data[field] as int? ?? 0)
                                    : null);
                          final metricDates = isDailyMetric
                              ? statusDates
                              : (dates is Map ? dates[field] : null);
                          return Expanded(
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: count == null
                                    ? null
                                    : () => showMetricDates(
                                        label,
                                        field,
                                        metricDates,
                                        count,
                                      ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 3,
                                    horizontal: 2,
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SizedBox(
                                        height: MediaQuery.textScalerOf(
                                          context,
                                        ).scale(34),
                                        child: Text(
                                          label,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                            height: 1.3,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        count?.toString() ?? '-',
                                        style: TextStyle(
                                          color: palette.accent,
                                          fontSize: 17,
                                          fontWeight: FontWeight.w800,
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
                ),
              ),
          ],
        ),
      );
    },
  );

  Future<void> showMetricDates(
    String label,
    String metric,
    Object? dates,
    int total,
  ) async {
    final canRequest = !const {
      'attendance_days',
      'cuti',
      'sakit',
    }.contains(metric);
    final entries = dates is List
        ? dates
              .map((date) => DateTime.tryParse('$date'))
              .whereType<DateTime>()
              .toList()
        : <DateTime>[];
    final selected = await showModalBottomSheet<DateTime>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Heading(label),
                trailing: TextButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Tutup'),
                ),
              ),
              if (entries.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  child: Text(
                    total == 0
                        ? 'Tidak ada tanggal pada periode ini.'
                        : 'Rincian tanggal belum tersedia.',
                  ),
                )
              else
                Flexible(
                  child: FutureBuilder<List<Json>>(
                    future: future,
                    builder: (context, snapshot) {
                      final rows = {
                        for (final row in snapshot.data ?? <Json>[])
                          row['work_date']: row,
                      };
                      return ListView.separated(
                        shrinkWrap: true,
                        itemCount: entries.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, index) {
                          final date = entries[index];
                          final row = rows[dateKey(date)];
                          final subtitle = switch (metric) {
                            'late_clock_in' when row?['check_in_at'] != null =>
                              'Clock In ${historyClock(row?['check_in_at'])} ? ${row?['late_minutes'] ?? 0} mnt',
                            'early_clock_out'
                                when row?['check_out_at'] != null =>
                              'Clock Out ${historyClock(row?['check_out_at'])} ? ${row?['early_minutes'] ?? 0} mnt',
                            _ => null,
                          };
                          void chooseDate() =>
                              Navigator.pop(sheetContext, date);
                          return ListTile(
                            title: Text(
                              '${date.day} ${months[date.month - 1]} ${date.year}',
                            ),
                            subtitle: subtitle == null ? null : Text(subtitle),
                            onTap: canRequest ? chooseDate : null,
                            trailing: canRequest
                                ? TextButton(
                                    onPressed: chooseDate,
                                    child: const Text('Ajukan'),
                                  )
                                : null,
                          );
                        },
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || selected == null) return;
    List<Json> rows = [];
    try {
      rows = await future;
    } catch (_) {
      // The summary still supplies the date when history is unavailable.
    }
    if (!mounted) return;
    final row = rows
        .where((row) => row['work_date'] == dateKey(selected))
        .firstOrNull;
    final adjustment = switch (metric) {
      'late_clock_in' when row?['check_in_at'] != null => 'in',
      'early_clock_out' => 'out',
      _ => null,
    };
    final mode = switch (metric) {
      'no_clock_out' || 'early_clock_out' => 'out',
      'absent' when row?['check_out_at'] == null => 'both',
      _ => 'in',
    };
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => RequestForm(
          session: widget.session,
          type: 'koreksi',
          attendanceDate: selected,
          initialCorrectionMode: mode,
          adjustRecordedClock: adjustment,
        ),
      ),
    );
    if (mounted) refresh();
  }

  Widget historyList(
    List<Json> rows,
    List<Json> holidays,
    Json? summary,
    ({DateTime from, DateTime to}) period,
  ) {
    final statuses = summary?['day_statuses'];
    final requests = summary?['day_requests'];
    final datesByMetric = summary?['dates'];
    final metricDates = <String, Set<String>>{
      if (datesByMetric is Map)
        for (final field in const [
          'late_clock_in',
          'early_clock_out',
          'no_clock_in',
          'no_clock_out',
        ])
          if (datesByMetric[field] is List)
            field: (datesByMetric[field] as List).whereType<String>().toSet(),
    };
    final holidaysByDate = <String, String>{
      for (final holiday in holidays)
        if (DateTime.tryParse('${holiday['date']}') case final date?)
          dateKey(date): holiday['name']?.toString().trim() ?? '',
    };
    final byDate = {for (final row in rows) row['work_date']: row};
    final dates = [
      for (
        var date = period.from;
        !date.isAfter(period.to);
        date = DateTime(date.year, date.month, date.day + 1)
      )
        date,
    ];
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(10, 7, 10, 9),
          child: Row(
            children: [
              Expanded(flex: 5, child: Text('Tanggal')),
              Expanded(
                flex: 3,
                child: Text('Clock In', textAlign: TextAlign.center),
              ),
              Expanded(
                flex: 3,
                child: Text('Clock Out', textAlign: TextAlign.center),
              ),
              SizedBox(width: 22),
            ],
          ),
        ),
        const Divider(height: 1, color: mobileBorder),
        for (final date in dates)
          historyDay(
            date,
            byDate[dateKey(date)],
            holidaysByDate[dateKey(date)],
            statuses is Map ? statuses[dateKey(date)] as String? : null,
            metricDates,
            requests is Map ? requests[dateKey(date)] as Map? : null,
          ),
      ],
    );
  }

  String historyClock(Object? value) =>
      value == null ? '-' : displayClock(value);

  void showHistoryDetail(
    DateTime date,
    Json? row, {
    required String? recapLabel,
    String? requestLabel,
    String? requestReason,
    required bool late,
    required bool early,
  }) {
    final id = int.tryParse('${row?['id']}');
    Future<Json>? evidence = id == null
        ? null
        : widget.session.api.send('attendance/history/$id/evidence');
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => StatefulBuilder(
        builder: (context, updateSheet) => SafeArea(
          top: false,
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(22, 4, 22, 20),
            children: [
              Heading(
                '${weekdays[date.weekday - 1]}, ${date.day} ${months[date.month - 1]}',
              ),
              if (recapLabel != null)
                Text(recapLabel)
              else if (row?['status'] case final String status)
                Align(
                  alignment: Alignment.centerLeft,
                  child: StatusPill(status),
                ),
              if (requestLabel != null || requestReason != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(requestLabel ?? 'Keterangan pengajuan'),
                  subtitle: requestReason == null ? null : Text(requestReason),
                ),
              const SizedBox(height: 12),
              FutureBuilder<Json>(
                future: evidence,
                builder: (context, snapshot) {
                  final events = (snapshot.data?['data'] as List? ?? const [])
                      .whereType<Json>();
                  final effective = {
                    for (final item in events)
                      if (item['effective'] != false) item['action']: item,
                  };
                  final additional = events
                      .where((item) => item['effective'] == false)
                      .toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (snapshot.connectionState == ConnectionState.waiting)
                        const LinearProgressIndicator()
                      else if (snapshot.hasError)
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Foto dan koordinat belum dapat dimuat.',
                              ),
                            ),
                            TextButton(
                              onPressed: () => updateSheet(() {
                                evidence = widget.session.api.send(
                                  'attendance/history/$id/evidence',
                                );
                              }),
                              child: const Text('Coba lagi'),
                            ),
                          ],
                        ),
                      for (final (label, action, key) in [
                        ('Clock In', 'check-in', 'check_in_at'),
                        ('Clock Out', 'check-out', 'check_out_at'),
                      ])
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: historyEvidenceCard(
                            label,
                            row?[key],
                            effective[action],
                          ),
                        ),
                      if (additional.isNotEmpty)
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: const Text('Transaksi tambahan'),
                          subtitle: Text('${additional.length} catatan'),
                          children: [
                            for (final item in additional)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: historyEvidenceCard(
                                  item['action'] == 'check-in'
                                      ? 'Clock In'
                                      : 'Clock Out',
                                  item['server_time'],
                                  item,
                                ),
                              ),
                          ],
                        ),
                    ],
                  );
                },
              ),
              if (late)
                ListTile(
                  title: const Text('Keterlambatan'),
                  trailing: Text('${row!['late_minutes']} menit'),
                ),
              if (early)
                ListTile(
                  title: const Text('Early Clock Out'),
                  trailing: Text('${row!['early_minutes']} menit'),
                ),
              if (recapLabel == null &&
                  row != null &&
                  row['permission_label'] is String)
                ListTile(title: Text(row['permission_label'] as String)),
            ],
          ),
        ),
      ),
    );
  }

  Widget historyEvidenceCard(String label, Object? timestamp, Json? event) {
    final photoId = int.tryParse('${event?['id']}');
    final lat = event?['latitude'];
    final lng = event?['longitude'];
    final hasPhoto = event?['photo_available'] == true && photoId != null;
    return Surface(
      padding: const EdgeInsets.all(13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(
                historyClock(timestamp),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          if (event != null) ...[
            const SizedBox(height: 10),
            if (event['location_name'] case final String name)
              Text(name, style: const TextStyle(color: muted)),
            if (lat != null && lng != null)
              SelectableText(
                '$lat, $lng',
                style: const TextStyle(fontSize: 13),
              ),
            if (event['accuracy_m'] != null)
              Text(
                'Akurasi GPS ${event['accuracy_m']} m',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            const SizedBox(height: 9),
            if (hasPhoto)
              _AttendancePhoto(
                key: ValueKey(photoId),
                api: widget.session.api,
                path: 'attendance/transactions/$photoId/photo',
              )
            else
              const Text(
                'Foto tidak tersedia untuk transaksi ini.',
                style: TextStyle(color: muted, fontSize: 12),
              ),
          ],
        ],
      ),
    );
  }

  Widget historyDay(
    DateTime date,
    Json? row,
    String? holiday,
    String? recapStatus,
    Map<String, Set<String>> metricDates,
    Map? request,
  ) {
    final entry = historyClock(row?['check_in_at']);
    final exit = historyClock(row?['check_out_at']);
    final key = dateKey(date);
    final early =
        recapStatus == null ||
            (metricDates['early_clock_out']?.contains(key) ?? false)
        ? int.tryParse('${row?['early_minutes']}') ?? 0
        : 0;
    final late =
        recapStatus == null ||
            (metricDates['late_clock_in']?.contains(key) ?? false)
        ? int.tryParse('${row?['late_minutes']}') ?? 0
        : 0;
    final office =
        (row?['employee_snapshot'] as Map?)?['office_name'] as String?;
    final dayName = weekdays[date.weekday - 1];
    final dateText =
        '${dayName.substring(0, 3)}, ${date.day.toString().padLeft(2, '0')} '
        '${months[date.month - 1].substring(0, 3)}';
    final dateColor = switch (date.weekday) {
      _ when holiday != null => _historyHolidayColor,
      DateTime.sunday => _historyHolidayColor,
      DateTime.saturday => const Color(0xff5176a4),
      _ => navy,
    };
    final recapLabel = switch (recapStatus) {
      'off_schedule' when entry != '-' || exit != '-' => 'Di luar jadwal',
      'cuti' => 'Cuti disetujui',
      'sakit' => 'Sakit disetujui',
      'izin' => 'Izin disetujui',
      'absent' => 'Absent',
      'unrecorded' => 'Belum tercatat',
      'attendance_days'
          when (metricDates['no_clock_out']?.contains(key) ?? false) =>
        'No Clock Out',
      'attendance_days'
          when (metricDates['no_clock_in']?.contains(key) ?? false) =>
        'No Clock In',
      _ => null,
    };
    final requestLabel = (request?['label'] as String?)?.trim();
    final requestReason = (request?['reason'] as String?)?.trim();
    final leaveLabel = switch (recapStatus) {
      'cuti' => 'Cuti',
      'sakit' => 'Sakit',
      _ => null,
    };
    final fillsClockColumns = leaveLabel != null && entry == '-' && exit == '-';
    final permission = recapStatus == null && row != null
        ? row['permission_label'] as String?
        : null;
    final holidayLabel = holiday == '' ? 'Hari libur' : holiday;
    const warning = Color(0xffad6400);
    return Column(
      children: [
        InkWell(
          onTap: () => showHistoryDetail(
            date,
            row,
            recapLabel: recapLabel,
            requestLabel: requestLabel?.isNotEmpty == true
                ? requestLabel
                : null,
            requestReason: requestReason?.isNotEmpty == true
                ? requestReason
                : null,
            late: late > 0,
            early: early > 0,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
            child: Row(
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        dateText,
                        semanticsLabel:
                            '$dayName, ${date.day} ${months[date.month - 1]}',
                        style: TextStyle(
                          color: dateColor,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (office != null && office.trim().isNotEmpty)
                        Text(
                          office,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                      if (holidayLabel != null)
                        Text(
                          holidayLabel,
                          style: const TextStyle(
                            color: _historyHolidayColor,
                            fontSize: 12,
                          ),
                        ),
                      if (recapLabel != null || permission != null)
                        Text(
                          (recapLabel ?? permission)!,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),

                      if (early > 0)
                        Text(
                          'Early Clock Out · $early mnt',
                          style: const TextStyle(
                            color: warning,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                    ],
                  ),
                ),
                if (fillsClockColumns)
                  Expanded(
                    flex: 6,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Column(
                        children: [
                          Text(
                            leaveLabel,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                else ...[
                  Expanded(
                    flex: 3,
                    child: Text(
                      entry,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: late > 0
                            ? warning
                            : entry == '-'
                            ? muted
                            : navy,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      exit,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: early > 0
                            ? warning
                            : exit == '-'
                            ? muted
                            : navy,
                      ),
                    ),
                  ),
                ],
                const SizedBox(
                  width: 22,
                  child: Icon(Icons.chevron_right, size: 18, color: muted),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1, color: mobileBorder),
      ],
    );
  }

  void refresh() => setState(load);
  @override
  Widget build(BuildContext context) {
    if (widget.kind == 'calendar') {
      return WorkCalendarBody(session: widget.session);
    }
    return RefreshIndicator(
      onRefresh: () async {
        refresh();
        try {
          await future;
        } catch (_) {
          // The list renders the request error and the retry action.
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.all(
          widget.kind == 'history' ? 15 : 20,
        ).add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom)),
        children: [
          if (widget.kind == 'history') ...[historyPeriod(), summaryCard()],
          if (widget.kind == 'notifications') ...[
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Semua')),
                ButtonSegment(value: true, label: Text('Belum dibaca')),
              ],
              selected: {unreadOnly},
              onSelectionChanged: (v) => setState(() => unreadOnly = v.first),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () async {
                  try {
                    final rows = await future;
                    for (final row in rows.where(isUnread)) {
                      await widget.session.api.send(
                        'notifications/${row['id']}/read',
                        method: 'POST',
                      );
                    }
                    refresh();
                  } catch (e) {
                    if (context.mounted) {
                      message(context, e);
                    }
                  }
                },
                icon: const Icon(Icons.done_all),
                label: const Text('Tandai semua dibaca'),
              ),
            ),
            const SizedBox(height: 12),
          ],
          if (widget.kind == 'documents') ...[
            TextField(
              decoration: const InputDecoration(
                hintText: 'Cari dokumen',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => search = v.toLowerCase()),
            ),
            const SizedBox(height: 16),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Perusahaan')),
                ButtonSegment(value: 1, label: Text('Pribadi')),
              ],
              selected: {filter},
              onSelectionChanged: (v) => setState(() => filter = v.first),
            ),
          ],
          SizedBox(height: widget.kind == 'history' ? 6 : 18),
          FutureBuilder<List<Json>>(
            key: widget.kind == 'history' ? ValueKey(month) : null,
            future: future,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Column(
                  children: [
                    Empty(snapshot.error.toString()),
                    TextButton(
                      onPressed: refresh,
                      child: const Text('Coba lagi'),
                    ),
                  ],
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: BouncingDots());
              }
              var rows = snapshot.data!;
              if (widget.kind == 'history') {
                return FutureBuilder<List<Json>>(
                  future: historyHolidays,
                  builder: (context, holidays) => FutureBuilder<Json>(
                    key: ValueKey(('attendance-summary-dates', month)),
                    future: historySummary,
                    builder: (context, summary) =>
                        FutureBuilder<({DateTime from, DateTime to})>(
                          future: historyRange,
                          builder: (context, range) => range.hasData
                              ? historyList(
                                  rows,
                                  holidays.data ?? const [],
                                  summary.data,
                                  range.data!,
                                )
                              : const Center(child: BouncingDots()),
                        ),
                  ),
                );
              }
              if (widget.kind == 'notifications' && unreadOnly) {
                rows = rows
                    .where(
                      (row) =>
                          isUnread(row) ||
                          expandedNotifications.contains(row['id'].toString()),
                    )
                    .toList();
              }
              if (widget.kind == 'documents') {
                rows = rows
                    .where(
                      (r) =>
                          (filter == 1
                              ? r['employee_id'] != null
                              : r['employee_id'] == null) &&
                          r['title'].toString().toLowerCase().contains(search),
                    )
                    .toList();
              }
              if (rows.isEmpty) {
                return Empty(switch (widget.kind) {
                  'payslips' =>
                    'Belum ada slip gaji yang diterbitkan untuk Anda.',
                  'notifications' => 'Belum ada notifikasi.',
                  'documents' => 'Belum ada dokumen yang tersedia.',
                  _ => 'Belum ada data.',
                });
              }
              return Column(
                children: [
                  for (final row in rows)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: record(row),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget record(Json row) {
    final kind = widget.kind;
    if (kind == 'notifications') return notificationCard(row);
    if (kind == 'documents') {
      return Surface(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(
            Icons.picture_as_pdf_outlined,
            color: teal,
            size: 32,
          ),
          title: Text(
            row['title'] ?? row['original_name'] ?? '',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: Text('Diunggah ${dateLabel(row['created_at'])}'),
          trailing: IconButton(
            tooltip: 'Unduh dokumen',
            icon: const Icon(Icons.download_outlined, color: teal),
            onPressed: () => download(
              'documents/${row['id']}/download',
              row['original_name'] ?? 'dokumen.pdf',
            ),
          ),
        ),
      );
    }
    if (kind == 'devices') {
      return Surface(
        child: ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(
            row['platform'] == 'ios' ? Icons.phone_iphone : Icons.phone_android,
            color: teal,
          ),
          title: Text(row['name'] ?? ''),
          subtitle: Text(
            row['device_id'] == widget.session.device
                ? 'Perangkat ini'
                : row['platform'] ?? '',
          ),
          trailing: row['active'] == true
              ? IconButton(
                  tooltip: 'Cabut perangkat',
                  icon: const Icon(Icons.link_off),
                  onPressed: () async {
                    final yes = await showDialog<bool>(
                      context: context,
                      builder: (c) => AlertDialog(
                        title: const Text('Cabut perangkat ini?'),
                        content: const Text(
                          'Perangkat yang dicabut tidak dapat dipakai untuk absensi hingga diaktifkan admin.',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(c, false),
                            child: const Text('Batal'),
                          ),
                          TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Cabut'),
                          ),
                        ],
                      ),
                    );
                    if (yes == true) {
                      try {
                        await widget.session.api.send(
                          'devices/${row['id']}',
                          method: 'DELETE',
                        );
                        refresh();
                      } catch (e) {
                        if (mounted) {
                          message(context, e);
                        }
                      }
                    }
                  },
                )
              : const Text('Dicabut', style: TextStyle(color: muted)),
        ),
      );
    }
    if (kind == 'payslips') {
      return Surface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row['period'] ?? '',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            const Text('Take home pay', style: TextStyle(color: muted)),
            Text(
              rupiah(row['net_pay']),
              style: const TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w800,
                color: teal,
              ),
            ),
            const Divider(height: 28),
            for (final item in [
              ('Pendapatan', row['gross_pay']),
              ('Potongan', row['deduction_total']),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(child: Text(item.$1)),
                    Text(rupiah(item.$2)),
                  ],
                ),
              ),
            TextButton.icon(
              onPressed: () => download(
                'payslips/${row['id']}/download',
                'slip-${row['period']}.pdf',
              ),
              icon: const Icon(Icons.download),
              label: const Text('Unduh PDF'),
            ),
          ],
        ),
      );
    }
    return MobileCard(
      raised: kind == 'announcements',
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.campaign_outlined, color: teal),
        title: Text(
          row['title'] ?? '',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(row['body'] ?? '', style: const TextStyle(height: 1.5)),
        ),
      ),
    );
  }

  bool isUnread(Json row) =>
      row['read_at'] == null &&
      !readNotifications.contains(row['id'].toString());

  Future<void> markNotificationRead(Json row) async {
    final id = row['id'].toString();
    if (!isUnread(row) || !markingNotifications.add(id)) return;
    try {
      await widget.session.api.send('notifications/$id/read', method: 'POST');
      if (mounted) setState(() => readNotifications.add(id));
    } catch (error) {
      if (mounted) message(context, error);
    } finally {
      markingNotifications.remove(id);
    }
  }

  Widget notificationCard(Json row) {
    final id = row['id'].toString();
    final body = row['body']?.toString() ?? '';
    final decision = requestDecision.firstMatch(body);
    final requestId = decision?.group(1);
    final status = decision?.group(2);
    final received = DateTime.tryParse(row['created_at']?.toString() ?? '');
    final statusLabel = switch (status) {
      'approved' => 'Disetujui',
      'rejected' => 'Ditolak',
      'cancelled' => 'Dibatalkan',
      _ => null,
    };

    return MobileCard(
      raised: true,
      padding: EdgeInsets.zero,
      child: ExpansionTile(
        key: ValueKey('notification-$id'),
        initiallyExpanded: expandedNotifications.contains(id),
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        leading: Icon(Icons.notifications_outlined, color: palette.accent),
        title: Text(
          row['title']?.toString() ?? 'Notifikasi',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        subtitle: Row(
          children: [
            Expanded(
              child: Text(
                statusLabel == null
                    ? body
                    : 'Pengajuan #$requestId · $statusLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (isUnread(row))
              Semantics(
                label: 'Belum dibaca',
                child: Icon(Icons.circle, color: palette.accent, size: 8),
              ),
          ],
        ),
        onExpansionChanged: (expanded) {
          setState(() {
            if (expanded) {
              expandedNotifications.add(id);
              if (requestId != null) {
                notificationRequests ??= widget.session.api
                    .list('requests')
                    .onError((_, _) => <Json>[]);
              }
            } else {
              expandedNotifications.remove(id);
            }
          });
          if (expanded) markNotificationRead(row);
        },
        children: [
          const Divider(height: 18),
          if (requestId == null && body.isNotEmpty)
            Text(body, style: const TextStyle(height: 1.5)),
          if (requestId != null)
            FutureBuilder<List<Json>>(
              future: notificationRequests,
              builder: (context, snapshot) {
                final request = snapshot.data
                    ?.where((item) => item['id'].toString() == requestId)
                    .firstOrNull;
                final requestType = request?['type'];
                final leaveType =
                    (request?['details'] as Map?)?['leave_type_name'];
                final type =
                    leaveType ?? requestNames[requestType] ?? requestType;
                final start = request?['start_date'];
                final end = request?['end_date'];
                final rejection =
                    request?['status'] == status && status == 'rejected'
                    ? (request?['rejection_reason']?.toString().trim())
                    : null;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      type == null
                          ? 'Pengajuan #$requestId'
                          : '$type · #$requestId',
                    ),
                    if (start != null)
                      Text(
                        start == end || end == null
                            ? dateLabel(start)
                            : '${dateLabel(start)} – ${dateLabel(end)}',
                      ),
                    if (status != null)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: StatusPill(status),
                        ),
                      ),
                    if (rejection != null && rejection.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Text('Alasan penolakan: $rejection'),
                      ),
                  ],
                );
              },
            ),
          if (received != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                '${dateLabel(received.toUtc().add(const Duration(hours: 7)))} · ${displayClock(received)} WIB',
                style: const TextStyle(color: muted, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> download(String path, String name) async {
    message(context, 'Mengunduh dokumen…');
    try {
      await widget.session.api.download(path, name);
    } catch (e) {
      if (mounted) {
        message(context, e);
      }
    }
  }
}
