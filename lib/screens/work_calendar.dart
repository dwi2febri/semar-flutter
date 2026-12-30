import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/api_image.dart';
import '../core/ui.dart';

const _workColor = Color(0xff278447);
const _workMarker = Color(0xff72b995);
const _leaveMarker = Color(0xff80a9d9);
const _holidayMarker = Color(0xffdb8996);
const _holidayText = Color(0xffa64757);
const _dayLabels = ['Min', 'Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab'];
const _leaveLabels = {'cuti': 'Cuti', 'izin': 'Izin', 'sakit': 'Sakit'};

class WorkCalendarBody extends StatefulWidget {
  const WorkCalendarBody({super.key, required this.session});

  final Session session;

  @override
  State<WorkCalendarBody> createState() => _WorkCalendarBodyState();
}

class _WorkCalendarBodyState extends State<WorkCalendarBody> {
  late DateTime selected = widget.session.wibNow;
  late DateTime month = DateTime(selected.year, selected.month);
  late Future<List<List<Json>>> workData = loadWork();
  late Future<List<Json>> personalEntries = loadAgenda();
  late Future<Json> peopleEntries = loadPeople();
  AppPalette get palette => AppPalette.of(context);
  Color get agendaMarker => Color.lerp(palette.accent, Colors.white, .38)!;

  Future<List<List<Json>>> loadWork() {
    final first = dateKey(month);
    final last = dateKey(DateTime(month.year, month.month + 1, 0));
    return Future.wait([
      widget.session.api.list('calendar'),
      widget.session.api.list('me/schedule?from=$first&to=$last'),
      widget.session.api.list('requests?status=approved&from=$first&to=$last'),
    ]);
  }

  Future<List<Json>> loadAgenda() => widget.session.api.list(
    'calendar/agenda?month=${dateKey(month).substring(0, 7)}',
  );

  Future<Json> loadPeople() => widget.session.api.send(
    'calendar/people?month=${dateKey(month).substring(0, 7)}',
  );

  Future<void> refresh() async {
    setState(() {
      workData = loadWork();
      personalEntries = loadAgenda();
      peopleEntries = loadPeople();
    });
    try {
      await Future.wait([
        workData,
        personalEntries,
        peopleEntries,
      ], eagerError: false);
    } catch (_) {
      // Each calendar section shows its own loading error.
    }
  }

  void select(DateTime day, {bool refreshAgenda = false}) {
    final nextMonth = DateTime(day.year, day.month);
    setState(() {
      selected = day;
      if (month != nextMonth) {
        month = nextMonth;
        workData = loadWork();
        personalEntries = loadAgenda();
        peopleEntries = loadPeople();
      } else if (refreshAgenda) {
        personalEntries = loadAgenda();
      }
    });
  }

  Future<void> editAgenda([Json? entry]) async {
    final changed = await showModalBottomSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AgendaEditor(
        session: widget.session,
        selectedDate: selected,
        entry: entry,
      ),
    );
    if (mounted && changed != null) select(changed, refreshAgenda: true);
  }

  bool covers(Json request, String day) {
    final from = DateTime.tryParse('${request['start_date']}');
    final to = DateTime.tryParse('${request['end_date']}');
    return from != null &&
        to != null &&
        dateKey(from).compareTo(day) <= 0 &&
        dateKey(to).compareTo(day) >= 0;
  }

  Map<String, List<Json>> byDay(List<Json> entries, String field) {
    final result = <String, List<Json>>{};
    for (final entry in entries) {
      final day = DateTime.tryParse('${entry[field]}');
      if (day != null) (result[dateKey(day)] ??= []).add(entry);
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final buttonBottom = MediaQuery.paddingOf(context).bottom + 8;
    final buttonHeight = math.max(
      48.0,
      MediaQuery.textScalerOf(context).scale(14) + 24,
    );

    return Stack(
      fit: StackFit.expand,
      children: [
        RefreshIndicator(
          onRefresh: refresh,
          child: FutureBuilder<List<List<Json>>>(
            future: workData,
            builder: (context, work) => FutureBuilder<List<Json>>(
              future: personalEntries,
              builder: (context, personal) {
                final workRows = work.connectionState == ConnectionState.done
                    ? work.data
                    : null;
                final agendaRows =
                    personal.connectionState == ConnectionState.done
                    ? personal.data
                    : null;
                return calendar(
                  work,
                  personal,
                  workRows,
                  agendaRows ?? [],
                  bottomClearance: buttonBottom + buttonHeight + 12,
                );
              },
            ),
          ),
        ),
        Positioned(
          left: 16,
          right: 16,
          bottom: buttonBottom,
          child: Center(
            child: SizedBox(
              height: buttonHeight,
              child: OutlinedButton.icon(
                key: const ValueKey('floating-agenda-button'),
                onPressed: () => editAgenda(),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppPalette.of(context).accent,
                  elevation: 4,
                  shadowColor: const Color(0x33799bbd),
                  side: const BorderSide(color: mobileBorder),
                  shape: const StadiumBorder(),
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                iconAlignment: IconAlignment.end,
                icon: const ExcludeSemantics(
                  child: Text('+', style: TextStyle(fontSize: 24, height: 1)),
                ),
                label: Text(
                  'Tambah pd ${selected.day} ${months[selected.month - 1].substring(0, 3)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget calendar(
    AsyncSnapshot<List<List<Json>>> work,
    AsyncSnapshot<List<Json>> personal,
    List<List<Json>>? workRows,
    List<Json> agendaRows, {
    required double bottomClearance,
  }) {
    final holidays = byDay(workRows?[0] ?? [], 'date');
    final schedule = byDay(workRows?[1] ?? [], 'work_date');
    final leaves = (workRows?[2] ?? [])
        .where(
          (row) =>
              row['status'] == 'approved' &&
              _leaveLabels.containsKey(row['type']),
        )
        .toList();
    final agenda = byDay(agendaRows, 'agenda_date');
    final day = dateKey(selected);
    final today = dateKey(widget.session.wibNow);
    final selectedHolidays = holidays[day] ?? [];
    final selectedSchedule = schedule[day] ?? [];
    final selectedLeaves = leaves.where((row) => covers(row, day)).toList();
    final selectedAgenda = agenda[day] ?? [];
    final monthKey = dateKey(month).substring(0, 7);
    final monthHolidays = (workRows?[0] ?? [])
        .where((row) => '${row['date']}'.startsWith(monthKey))
        .toList();
    final waiting =
        work.connectionState == ConnectionState.waiting ||
        personal.connectionState == ConnectionState.waiting;

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(16, 14, 16, bottomClearance),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${months[month.month - 1]} ${month.year}',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
            ),
            IconButton(
              tooltip: 'Bulan sebelumnya',
              onPressed: () => select(DateTime(month.year, month.month - 1)),
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: 'Bulan berikutnya',
              onPressed: () => select(DateTime(month.year, month.month + 1)),
              icon: const Icon(Icons.chevron_right),
            ),
            IconButton(
              tooltip: 'Hari ini',
              onPressed: () => select(widget.session.wibNow),
              icon: Icon(Icons.today_outlined, color: palette.accent),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            for (final (index, name) in _dayLabels.indexed)
              Expanded(
                child: Text(
                  name.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    color: index == 0 ? _holidayText : muted,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        LayoutBuilder(
          builder: (context, constraints) {
            final offset = month.weekday % 7;
            final days = DateTime(month.year, month.month + 1, 0).day;
            return GridView.builder(
              primary: false,
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: ((days + offset + 6) ~/ 7) * 7,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                crossAxisSpacing: 3,
                mainAxisSpacing: 3,
                mainAxisExtent: (constraints.maxWidth / 7).clamp(40.0, 58.0),
              ),
              itemBuilder: (context, index) {
                final date = DateTime(
                  month.year,
                  month.month,
                  index - offset + 1,
                );
                final key = dateKey(date);
                final active = key == day;
                final mutedDate = date.month != month.month;
                final markers = [
                  if (schedule.containsKey(key)) _workMarker,
                  if (leaves.any((entry) => covers(entry, key))) _leaveMarker,
                  if (holidays.containsKey(key)) _holidayMarker,
                  if (agenda.containsKey(key)) agendaMarker,
                ];
                return Semantics(
                  selected: active,
                  label: dateLabel(key),
                  button: true,
                  child: InkWell(
                    onTap: () => select(date),
                    borderRadius: BorderRadius.circular(8),
                    child: Ink(
                      decoration: BoxDecoration(
                        color: active ? palette.blush : Colors.transparent,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: active ? palette.accent : Colors.transparent,
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(3, 4, 3, 4),
                      child: Column(
                        children: [
                          DecoratedBox(
                            decoration: BoxDecoration(
                              color: key == today
                                  ? palette.accent
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Text(
                                '${date.day}',
                                maxLines: 1,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: active || key == today
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: key == today
                                      ? Colors.white
                                      : mutedDate
                                      ? muted.withValues(alpha: .55)
                                      : index % 7 == 0 ||
                                            holidays.containsKey(key)
                                      ? _holidayText
                                      : navy,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(),
                          if (markers.isNotEmpty)
                            Row(
                              children: [
                                for (final color in markers)
                                  Expanded(
                                    child: Container(
                                      height: 3,
                                      margin: const EdgeInsets.symmetric(
                                        horizontal: 1,
                                      ),
                                      decoration: BoxDecoration(
                                        color: color,
                                        borderRadius: BorderRadius.circular(2),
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
              },
            );
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 5,
          children: [
            for (final (label, color) in [
              ('Jadwal kerja', _workMarker),
              ('Cuti / izin', _leaveMarker),
              ('Hari libur', _holidayMarker),
              ('Agenda pribadi', agendaMarker),
            ])
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.horizontal_rule, size: 15, color: color),
                  const SizedBox(width: 3),
                  Text(
                    label,
                    style: const TextStyle(color: muted, fontSize: 11),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 18),
        const Divider(height: 1),
        const SizedBox(height: 14),
        Semantics(
          header: true,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${selected.day}',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 9),
              Flexible(
                child: Text(
                  '${_dayLabels[selected.weekday % 7].toUpperCase()} · ${months[selected.month - 1]}',
                  style: const TextStyle(
                    color: muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        if (waiting) const Center(child: BouncingDots()),
        if (work.hasError || personal.hasError)
          TextButton(
            onPressed: refresh,
            child: Text(
              work.hasError
                  ? 'Jadwal belum bisa dimuat. Coba lagi'
                  : 'Agenda pribadi belum bisa dimuat. Coba lagi',
            ),
          ),
        if (!waiting &&
            !work.hasError &&
            !personal.hasError &&
            selectedHolidays.isEmpty &&
            selectedSchedule.isEmpty &&
            selectedLeaves.isEmpty &&
            selectedAgenda.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Belum ada agenda pada tanggal ini.',
              style: TextStyle(color: muted),
            ),
          ),
        for (final row in selectedHolidays)
          agendaTile(
            color: accentRed,
            title: row['name']?.toString() ?? 'Hari libur',
            time: 'Libur',
          ),
        for (final row in selectedLeaves)
          agendaTile(
            color: actionBlue,
            title: '${_leaveLabels[row['type']]} disetujui',
            time: 'Sehari',
            subtitle: row['reason']?.toString(),
          ),
        for (final row in selectedSchedule)
          agendaTile(
            color: _workColor,
            title: row['name']?.toString() ?? 'Jadwal kerja',
            time: displayClock(row['start_time']),
            subtitle:
                '${displayClock(row['start_time'])}–${displayClock(row['end_time'])} WIB',
          ),
        for (final row in selectedAgenda)
          agendaTile(
            color: palette.accent,
            title: row['title'].toString(),
            time: row['start_time'] == null
                ? 'Sehari'
                : displayClock(row['start_time']),
            subtitle: [
              if (row['start_time'] != null)
                '${displayClock(row['start_time'])}–${displayClock(row['end_time'])} WIB',
              if (row['notes'] case final String notes when notes.isNotEmpty)
                notes,
            ].join('\n'),
            onTap: () => editAgenda(row),
          ),
        peopleForDate(day, monthKey),
        if (monthHolidays.isNotEmpty) ...[
          const SizedBox(height: 10),
          const Divider(height: 1),
          ExpansionTile(
            key: ValueKey(monthKey),
            shape: const Border(),
            collapsedShape: const Border(),
            tilePadding: EdgeInsets.zero,
            leading: const Icon(
              Icons.event_outlined,
              color: _holidayText,
              size: 20,
            ),
            title: const Text(
              'Hari libur bulan ini',
              style: TextStyle(fontWeight: FontWeight.w700),
            ),
            children: [
              for (final row in monthHolidays)
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsetsDirectional.only(start: 32),
                  title: Text(row['name']?.toString() ?? 'Hari libur'),
                  subtitle: Text(dateLabel(row['date'])),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget peopleForDate(String day, String monthKey) => FutureBuilder<Json>(
    key: ValueKey(('people', monthKey)),
    future: peopleEntries,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: BouncingDots());
      }
      final data = snapshot.data?['data'];
      if (snapshot.hasError) {
        return TextButton(
          onPressed: () => setState(() => peopleEntries = loadPeople()),
          child: const Text(
            'Daftar cuti dan ulang tahun belum dapat dimuat. Coba lagi',
          ),
        );
      }

      final leaves = <int, Json>{};
      final birthdays = <Json>[];
      if (data is Map) {
        for (final row
            in (data['leaves'] as List? ?? const []).whereType<Json>()) {
          if (covers(row, day) && row['id'] is int)
            leaves[row['id'] as int] = row;
        }
        birthdays.addAll(
          (data['birthdays'] as List? ?? const []).whereType<Json>().where(
            (row) => row['date'] == day,
          ),
        );
      }
      return Column(
        children: [
          const Divider(height: 1),
          peopleSection(
            'Cuti',
            day,
            Icons.event_available_outlined,
            leaves.values,
            emptyMessage: 'Tidak ada pegawai cuti pada tanggal ini.',
          ),
          const Divider(height: 1),
          peopleSection(
            'Ulang tahun',
            day,
            Icons.cake_outlined,
            birthdays,
            emptyMessage: data is Map && data['birthdays_available'] == false
                ? 'Data ulang tahun belum tersedia dari SIMPEG.'
                : 'Tidak ada ulang tahun pada tanggal ini.',
          ),
        ],
      );
    },
  );

  Widget peopleSection(
    String label,
    String day,
    IconData icon,
    Iterable<Json> entries, {
    required String emptyMessage,
  }) => ExpansionTile(
    key: ValueKey((label, day)),
    shape: const Border(),
    collapsedShape: const Border(),
    tilePadding: EdgeInsets.zero,
    leading: Icon(icon, color: palette.accent, size: 20),
    title: Text(
      '$label (${entries.length})',
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
    children: [
      if (entries.isEmpty)
        ListTile(
          dense: true,
          title: Text(emptyMessage, style: const TextStyle(color: muted)),
        ),
      for (final row in entries)
        ListTile(
          dense: true,
          leading: calendarAvatar(row['photo_path']),
          title: Text(row['name'].toString()),
        ),
    ],
  );

  Widget calendarAvatar(Object? path) {
    final fallback = CircleAvatar(
      radius: 16,
      backgroundColor: palette.blush,
      foregroundColor: palette.accent,
      child: const Icon(Icons.person_outline, size: 18),
    );
    if (path is! String) return fallback;

    return ClipOval(
      child: SizedBox.square(
        dimension: 32,
        child: ApiImage(
          api: widget.session.api,
          path: path,
          fallback: fallback,
        ),
      ),
    );
  }

  Widget agendaTile({
    required Color color,
    required String title,
    required String time,
    String? subtitle,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 54,
            child: Text(
              time,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
          Container(
            width: 3,
            height: 17,
            margin: const EdgeInsets.only(top: 2),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (subtitle != null && subtitle.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      subtitle,
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ),
              ],
            ),
          ),
          if (onTap != null)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 8),
              child: Icon(Icons.chevron_right, size: 19, color: muted),
            ),
        ],
      ),
    ),
  );
}

class _AgendaEditor extends StatefulWidget {
  const _AgendaEditor({
    required this.session,
    required this.selectedDate,
    this.entry,
  });

  final Session session;
  final DateTime selectedDate;
  final Json? entry;

  @override
  State<_AgendaEditor> createState() => _AgendaEditorState();
}

class _AgendaEditorState extends State<_AgendaEditor> {
  final form = GlobalKey<FormState>();
  late final title = TextEditingController(
    text: widget.entry?['title']?.toString(),
  );
  late final notes = TextEditingController(
    text: widget.entry?['notes']?.toString(),
  );
  late DateTime date = widget.selectedDate;
  late bool allDay = widget.entry?['start_time'] == null;
  late TimeOfDay start = timeFrom(widget.entry?['start_time'], 9);
  late TimeOfDay end = timeFrom(widget.entry?['end_time'], 10);
  bool busy = false;
  String? error;
  String? previousPayload;
  String? creationKey;

  TimeOfDay timeFrom(dynamic value, int fallback) {
    final parts = value?.toString().split(':');
    if (parts == null || parts.length < 2)
      return TimeOfDay(hour: fallback, minute: 0);
    return TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1]));
  }

  String timeString(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    title.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || form.currentState?.validate() != true) return;
    if (!allDay && timeString(end).compareTo(timeString(start)) <= 0) {
      setState(() => error = 'Jam selesai harus setelah jam mulai.');
      return;
    }

    final payload = <String, dynamic>{
      'title': title.text.trim(),
      'agenda_date': dateKey(date),
      'start_time': allDay ? null : timeString(start),
      'end_time': allDay ? null : timeString(end),
      'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
    };
    final id = widget.entry?['id'];
    if (id == null) {
      final fingerprint = jsonEncode(payload);
      if (previousPayload != fingerprint) {
        previousPayload = fingerprint;
        creationKey = randomId();
      }
    }

    await submit(
      () => widget.session.api.send(
        id == null ? 'calendar/agenda' : 'calendar/agenda/$id',
        method: id == null ? 'POST' : 'PUT',
        body: payload,
        key: id == null ? creationKey : null,
      ),
    );
  }

  Future<void> delete() async {
    if (busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Hapus agenda pribadi?'),
        content: Text(title.text),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await submit(
      () => widget.session.api.send(
        'calendar/agenda/${widget.entry!['id']}',
        method: 'DELETE',
      ),
    );
  }

  Future<void> submit(Future<Json> Function() request) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await request();
      if (mounted) Navigator.pop(context, date);
    } catch (exception) {
      if (mounted) setState(() => error = exception.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> pickTime({required bool isStart}) async {
    final choice = await showTimePicker(
      context: context,
      initialTime: isStart ? start : end,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      if (isStart) {
        start = choice;
      } else {
        end = choice;
      }
      error = null;
    });
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.entry == null
                    ? 'Tambah agenda pribadi'
                    : 'Ubah agenda pribadi',
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: title,
                enabled: !busy,
                maxLength: 120,
                decoration: const InputDecoration(labelText: 'Judul agenda'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Isi judul agenda.'
                    : null,
              ),
              OutlinedButton.icon(
                onPressed: busy
                    ? null
                    : () async {
                        final choice = await showDatePicker(
                          context: context,
                          initialDate: date,
                          firstDate: DateTime(1000),
                          lastDate: DateTime(9999, 12, 31),
                        );
                        if (mounted && choice != null)
                          setState(() => date = choice);
                      },
                icon: const Icon(Icons.event_outlined),
                label: Text(dateLabel(dateKey(date))),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sepanjang hari'),
                value: allDay,
                onChanged: busy
                    ? null
                    : (value) => setState(() {
                        allDay = value;
                        error = null;
                      }),
              ),
              if (!allDay)
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: busy ? null : () => pickTime(isStart: true),
                      child: Text('Mulai ${timeString(start)} WIB'),
                    ),
                    OutlinedButton(
                      onPressed: busy ? null : () => pickTime(isStart: false),
                      child: Text('Selesai ${timeString(end)} WIB'),
                    ),
                  ],
                ),
              const SizedBox(height: 10),
              TextFormField(
                controller: notes,
                enabled: !busy,
                maxLength: 1000,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                ),
              ),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(error!, style: const TextStyle(color: accentRed)),
                ),
              FilledButton(
                onPressed: busy ? null : save,
                child: busy
                    ? const BouncingDots(dotSize: 6)
                    : const Text('Simpan agenda'),
              ),
              if (widget.entry != null)
                TextButton(
                  onPressed: busy ? null : delete,
                  child: const Text(
                    'Hapus agenda',
                    style: TextStyle(color: accentRed),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
