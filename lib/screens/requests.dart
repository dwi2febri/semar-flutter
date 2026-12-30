import '../core/leave_date_range_picker.dart';
import 'dart:io';
import 'package:camera/camera.dart' show XFile;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'dart:typed_data';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import '../core/api.dart';
import '../core/attachment_picker_stub.dart'
    if (dart.library.js_interop) '../core/attachment_picker_web.dart';
import '../core/ui.dart';

const requestNames = {
  'cuti': 'Cuti tahunan',
  'koreksi': 'Absensi',
  'sakit': 'Sakit',
  'izin': 'Izin',
  'lembur': 'Lembur',
  'klaim': 'Klaim',
};

String durationLabel(int minutes) {
  if (minutes < 60) return '$minutes menit';
  final hours = minutes ~/ 60;
  final remaining = minutes % 60;
  return remaining == 0 ? '$hours jam' : '$hours jam $remaining menit';
}

class RequestsBody extends StatefulWidget {
  final Session session;
  final int refreshVersion;
  final bool overtimeOnly;
  const RequestsBody({
    super.key,
    required this.session,
    this.refreshVersion = 0,
    this.overtimeOnly = false,
  });
  @override
  State<RequestsBody> createState() => _RequestsBodyState();
}

class _RequestsBodyState extends State<RequestsBody> {
  late Future<List<Json>> future;
  int filter = 0;
  @override
  void initState() {
    super.initState();
    refresh();
  }

  @override
  void didUpdateWidget(covariant RequestsBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.overtimeOnly != widget.overtimeOnly) {
      filter = 0;
    }
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      refresh();
    }
  }

  void refresh() {
    future = widget.session.api.list('requests');
  }

  Future<void> create() async {
    final type = widget.overtimeOnly
        ? 'lembur'
        : await showModalBottomSheet<String>(
            context: context,
            showDragHandle: true,
            isScrollControlled: true,
            builder: (sheetContext) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.only(bottom: 8),
                children: [
                  const Padding(
                    padding: EdgeInsets.all(12),
                    child: Text(
                      'Buat pengajuan',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  for (final entry in requestNames.entries)
                    ListTile(
                      leading: requestIcon(entry.key),
                      title: Text(entry.key == 'cuti' ? 'Cuti' : entry.value),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.pop(sheetContext, entry.key),
                    ),
                ],
              ),
            ),
          );
    if (type != null && mounted) {
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RequestForm(session: widget.session, type: type),
        ),
      );
      if (mounted) {
        setState(refresh);
      }
    }
  }

  Widget requestIcon(dynamic type) {
    if (type == 'cuti' || type == 'koreksi') {
      return PixelIcon(
        type == 'cuti' ? 'business-trip' : 'time',
        color: type == 'cuti'
            ? const Color(0xffc76685)
            : const Color(0xff6286c8),
      );
    }

    final (icon, color) = switch (type) {
      'sakit' => (Icons.medical_services_outlined, shortcutBlue),
      'izin' => (Icons.article_outlined, shortcutAmber),
      'lembur' => (Icons.schedule_outlined, shortcutViolet),
      _ => (Icons.receipt_long_outlined, shortcutGreen),
    };
    return Icon(icon, color: color, size: 25);
  }

  String requestTitle(Json row) {
    final type = row['type'];
    final leaveTypeName = (row['details'] as Map?)?['leave_type_name'];
    if (type == 'cuti' && leaveTypeName is String && leaveTypeName.isNotEmpty) {
      return leaveTypeName;
    }
    return requestNames[type] ?? type.toString();
  }

  String requestDuration(Json row) {
    if (row['type'] == 'klaim') return rupiah(row['amount']);
    if (row['type'] == 'koreksi') return '';
    final details = row['details'] as Map?;
    final minutes =
        details?['duration_minutes'] ??
        (row['type'] == 'lembur' ? row['duration'] : null);
    final value = int.tryParse(minutes?.toString() ?? '');
    if (value != null) return durationLabel(value);
    final days = row['duration'];
    return days == null ? '' : '$days hari';
  }

  String overtimeSubtitle(Json row) {
    final duration = requestDuration(row);
    final details = row['details'] as Map?;
    final from = details?['start_time'];
    final to = details?['end_time'];
    return from != null && to != null
        ? '$duration (${displayClock(from)}–${displayClock(to)} WIB)'
        : duration;
  }

  String requestPeriod(Json row) {
    final from = DateTime.tryParse(row['start_date'].toString());
    final to = DateTime.tryParse(row['end_date'].toString());
    if (from == null) return dateLabel(row['start_date']);
    if (to == null || dateKey(from) == dateKey(to)) return shortDate(from);
    if (from.month == to.month && from.year == to.year) {
      return '${from.day}–${shortDate(to)}';
    }
    return '${shortDate(from)} – ${shortDate(to)}';
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      if (mounted) {
        setState(refresh);
      }
      await future;
    },
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        16,
        15,
        16,
        20 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        PaletteAction(
          onPressed: create,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.add),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.overtimeOnly ? 'Ajukan lembur' : 'Buat pengajuan',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 15),
        if (widget.overtimeOnly)
          const Text(
            'Riwayat lembur',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          )
        else
          MobileFilters(
            labels: const ['Semua', 'Menunggu', 'Selesai'],
            selected: filter,
            onChanged: (value) => setState(() => filter = value),
          ),
        const SizedBox(height: 15),
        FutureBuilder<List<Json>>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Empty(snapshot.error.toString());
            }
            if (!snapshot.hasData) {
              return const Center(child: BouncingDots());
            }
            final rows = snapshot.data!
                .where((r) => !widget.overtimeOnly || r['type'] == 'lembur')
                .where(
                  (r) =>
                      filter == 0 ||
                      (filter == 1
                          ? r['status'] == 'submitted'
                          : r['status'] != 'submitted'),
                )
                .toList();
            if (rows.isEmpty) {
              return Empty(
                widget.overtimeOnly
                    ? 'Belum ada pengajuan lembur.'
                    : 'Belum ada pengajuan pada kategori ini.',
              );
            }
            return Column(
              children: [
                for (final row in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: MobileCard(
                      raised: true,
                      padding: const EdgeInsets.symmetric(horizontal: 11),
                      child: ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        dense: true,
                        shape: const Border(),
                        collapsedShape: const Border(),
                        leading: requestIcon(row['type']),

                        childrenPadding: const EdgeInsets.only(bottom: 16),
                        title: Text(
                          widget.overtimeOnly
                              ? requestPeriod(row)
                              : requestTitle(row),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          widget.overtimeOnly
                              ? overtimeSubtitle(row)
                              : [
                                  requestPeriod(row),
                                  if (requestDuration(row).isNotEmpty)
                                    '(${requestDuration(row)})',
                                ].join(' '),
                          style: const TextStyle(fontSize: 12, color: muted),
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            StatusPill(
                              row['status']?.toString() ?? 'submitted',
                            ),
                            const SizedBox(width: 3),
                            const Icon(Icons.chevron_right, size: 18),
                          ],
                        ),
                        children: [
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              row['reason'] ?? '',
                              style: const TextStyle(height: 1.5),
                            ),
                          ),
                          if (row['status'] == 'rejected') ...[
                            const SizedBox(height: 12),
                            RejectionReason(
                              reason: row['rejection_reason']?.toString(),
                            ),
                          ],
                          const SizedBox(height: 12),
                          if (row['type'] == 'koreksi')
                            for (final (key, caption) in const [
                              ('proposed_check_in', 'Clock In'),
                              ('proposed_check_out', 'Clock Out'),
                            ])
                              if ((row['details'] as Map?)?[key]
                                  case final String value)
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    '$caption: ${shortDate(DateTime.parse(value).toUtc().add(const Duration(hours: 7)))} ${displayClock(value)} WIB',
                                  ),
                                ),
                          if (row['type'] != 'koreksi')
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                requestDuration(row),
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: AppPalette.of(context).accent,
                                ),
                              ),
                            ),
                          const SizedBox(height: 14),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              'Diajukan ${dateLabel(row['created_at'])}',
                              style: const TextStyle(
                                color: muted,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          for (final (index, attachment)
                              in ((row['attachment_files'] as List?) ??
                                      const [])
                                  .indexed)
                            TextButton.icon(
                              onPressed: () async {
                                try {
                                  await widget.session.api.download(
                                    'requests/${row['id']}/attachment/$index',
                                    attachment['name'],
                                  );
                                } catch (e) {
                                  if (context.mounted) message(context, e);
                                }
                              },
                              icon: const Icon(Icons.attach_file),
                              label: Text(attachment['name']),
                            ),
                          if (row['attachment_name'] != null)
                            TextButton.icon(
                              onPressed: () async {
                                try {
                                  await widget.session.api.download(
                                    'requests/${row['id']}/attachment',
                                    row['attachment_name'],
                                  );
                                } catch (e) {
                                  if (context.mounted) {
                                    message(context, e);
                                  }
                                }
                              },
                              icon: const Icon(Icons.attach_file),
                              label: Text(row['attachment_name']),
                            ),
                          if (row['status'] == 'submitted')
                            TextButton(
                              onPressed: () async {
                                final yes = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Batalkan pengajuan?'),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(c, false),
                                        child: const Text('Kembali'),
                                      ),
                                      TextButton(
                                        onPressed: () => Navigator.pop(c, true),
                                        child: const Text('Batalkan pengajuan'),
                                      ),
                                    ],
                                  ),
                                );
                                if (yes == true) {
                                  try {
                                    await widget.session.api.send(
                                      'requests/${row['id']}/cancel',
                                      method: 'POST',
                                    );
                                    if (mounted) {
                                      setState(refresh);
                                    }
                                  } catch (e) {
                                    if (context.mounted) {
                                      message(context, e);
                                    }
                                  }
                                }
                              },
                              child: const Text('Batalkan pengajuan'),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    ),
  );
}

class RequestForm extends StatefulWidget {
  final Session session;
  final String type;
  final DateTime? attendanceDate;
  final String initialCorrectionMode;
  final String? adjustRecordedClock;

  const RequestForm({
    super.key,
    required this.session,
    required this.type,
    this.attendanceDate,
    this.initialCorrectionMode = 'both',
    this.adjustRecordedClock,
  });
  @override
  State<RequestForm> createState() => _RequestFormState();
}

class _RequestFormState extends State<RequestForm> {
  final form = GlobalKey<FormState>();
  final reason = TextEditingController(), amount = TextEditingController();
  DateTime start = DateTime.now(), end = DateTime.now();
  TimeOfDay from = const TimeOfDay(hour: 8, minute: 0),
      to = const TimeOfDay(hour: 10, minute: 0);
  bool hourly = false, busy = false;
  XFile? file;
  XFile? cachedAttachment;
  final correctionFiles = <XFile>[];
  bool attendanceDatePicked = false;
  bool checkoutNextDay = false;
  String correctionMode = 'both';
  TimeOfDay? proposedEntry, proposedExit;
  static const documentExtensions = [
    'pdf',
    'jpg',
    'jpeg',
    'png',
    'xlsx',
    'xls',
    'docx',
    'doc',
    'csv',
    'txt',
    'ppt',
    'pptx',
  ];
  int? replacement, leaveTypeId;
  List<Json>? leaveTypes;
  List<Json> coworkers = [];
  List<Json> leaveBalances = [];

  Json? get balance => leaveBalances
      .where(
        (item) =>
            item['year'] == start.year && item['leave_type_id'] == leaveTypeId,
      )
      .firstOrNull;
  Json? approver;
  List<Json>? workdays;
  String? error;
  String key = randomId();
  String get type => widget.type;
  AppPalette get palette => AppPalette.of(context);
  @override
  void initState() {
    super.initState();
    start = DateUtils.dateOnly(widget.attendanceDate ?? widget.session.wibNow);
    end = start;
    attendanceDatePicked = widget.attendanceDate != null;
    correctionMode = widget.initialCorrectionMode;
    if (type == 'lembur') {
      from = const TimeOfDay(hour: 18, minute: 0);
      to = const TimeOfDay(hour: 20, minute: 0);
    }
    if (type != 'koreksi') load();
  }

  @override
  void dispose() {
    reason.dispose();
    amount.dispose();
    if (cachedAttachment != null) deleteCachedFile(cachedAttachment!);
    for (final file in correctionFiles) {
      deleteCachedFile(file);
    }
    super.dispose();
  }

  Future<void> load() async {
    setState(() => error = null);
    final year = start.year;
    try {
      final values = await Future.wait([
        widget.session.api.send('requests/options'),
        if (type == 'cuti')
          widget.session.api.send('me/leave-balance?year=$year&by_type=1'),
      ]);
      if (mounted && year == start.year) {
        setState(() {
          if (type == 'cuti') {
            final data = values[1]['data'];
            leaveBalances = switch (data) {
              List items => items.cast<Json>(),
              Json legacy => [
                {...legacy, 'leave_type_id': 1},
              ],
              _ => [],
            };
          }
          approver = values[0]['approver'];
          coworkers = (values[0]['data'] as List).cast<Json>();
          leaveTypes = (values[0]['leave_types'] as List? ?? []).cast<Json>();
          leaveTypeId ??= leaveTypes!.length == 1
              ? leaveTypes!.single['id'] as int
              : null;
        });
      }
      await preview();
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    }
  }

  Future<void> preview() async {
    if (type != 'cuti') {
      return;
    }
    try {
      final fromDate = dateKey(start), toDate = dateKey(end);
      final result = await widget.session.api.list(
        'me/schedule?from=$fromDate&to=$toDate',
      );
      if (mounted && fromDate == dateKey(start) && toDate == dateKey(end)) {
        setState(() => workdays = result);
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    }
  }

  Future<void> date(bool first) async {
    final value = await showDatePicker(
      context: context,
      initialDate: first ? start : end,
      firstDate: first ? DateTime(widget.session.wibNow.year - 1) : start,
      builder: pickerTheme,
      lastDate: DateTime(widget.session.wibNow.year + 2, 12, 31),
    );
    if (value == null || !mounted) {
      return;
    }
    setState(() {
      if (first) {
        start = value;
        if (hasEndDate && end.isBefore(start)) {
          end = start;
        }
      } else {
        end = value;
      }
      key = randomId();
    });
    await preview();
    if (balance?['year'] != start.year && type == 'cuti') {
      await load();
    }
  }

  Future<void> time(bool first) async {
    final value = await showWheelTimePicker(
      context: context,
      initialTime: first ? from : to,
    );
    if (value != null && mounted) {
      setState(() {
        if (first) {
          from = value;
        } else {
          to = value;
        }
        key = randomId();
      });
    }
  }

  String timeKey(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  int get minutes => to.hour * 60 + to.minute - from.hour * 60 - from.minute;
  int get maxFileMb => type == 'cuti' || type == 'koreksi' ? 10 : 5;

  void deleteCachedFile(XFile file) {
    if (!kIsWeb) File(file.path).delete().ignore();
  }

  Future<XFile> cacheFile(PlatformFile picked) async {
    final limit = maxFileMb * 1024 * 1024;
    if ((await picked.length() ?? 0) > limit) {
      throw ApiException('Ukuran lampiran maksimal $maxFileMb MB per file.', 0);
    }
    final bytes = BytesBuilder();
    await for (final chunk in picked.readAsByteStream()) {
      if (bytes.length + chunk.length > limit) {
        throw ApiException(
          'Ukuran lampiran maksimal $maxFileMb MB per file.',
          0,
        );
      }
      bytes.add(chunk);
    }
    if (kIsWeb) return XFile.fromData(bytes.takeBytes(), name: picked.name);
    final directory = await getTemporaryDirectory();
    final cached = File('${directory.path}/semar-upload-${randomId()}.tmp');
    await cached.writeAsBytes(bytes.takeBytes());
    return NamedUploadFile(cached.path, name: picked.name);
  }

  Future<void> upload() async {
    final batch = <XFile>[];
    try {
      if (kIsWeb) {
        batch.addAll(
          await pickBrowserAttachments(
            extensions: type == 'koreksi'
                ? documentExtensions
                : type == 'sakit'
                ? ['pdf']
                : ['pdf', 'jpg', 'jpeg', 'png'],
            multiple: type == 'koreksi',
            maxBytes: maxFileMb * 1024 * 1024,
          ),
        );
      } else {
        final List<PlatformFile> files;
        if (type == 'koreksi') {
          files = await FilePicker.pickFiles(
            type: FileType.custom,
            allowedExtensions: documentExtensions,
          );
        } else {
          final selection = await FilePicker.pickFile(
            type: FileType.custom,
            allowedExtensions: type == 'sakit'
                ? ['pdf']
                : ['pdf', 'jpg', 'jpeg', 'png'],
          );
          files = [?selection];
        }
        if (files.isEmpty || !mounted) return;
        if (files.length + correctionFiles.length > 5) {
          throw ApiException('Maksimal 5 lampiran per pengajuan.', 0);
        }
        for (final picked in files) {
          batch.add(await cacheFile(picked));
        }
      }
      if (batch.isEmpty) return;
      if (batch.length + correctionFiles.length > 5) {
        throw ApiException('Maksimal 5 lampiran per pengajuan.', 0);
      }
      if (!mounted) {
        for (final file in batch) {
          deleteCachedFile(file);
        }
        return;
      }
      setState(() {
        if (type == 'koreksi') {
          correctionFiles.addAll(batch);
        } else {
          if (cachedAttachment != null) deleteCachedFile(cachedAttachment!);
          cachedAttachment = batch.single;
          file = batch.single;
        }
        key = randomId();
      });
    } catch (e) {
      for (final file in batch) {
        deleteCachedFile(file);
      }
      if (mounted) message(context, e);
    }
  }

  Future<void> chooseLeaveRange() async {
    final now = widget.session.wibNow;
    List<Json> holidays;
    try {
      holidays = await widget.session.api.list('calendar');
    } catch (_) {
      if (mounted) {
        message(
          context,
          'Kalender libur belum dapat dimuat. Periksa koneksi jaringan Anda, lalu coba lagi.',
        );
      }
      return;
    }
    if (!mounted) return;
    final range = await Navigator.of(context).push<DateTimeRange>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => LeaveDateRangePicker(
          initialRange: DateTimeRange(start: start, end: end),
          firstDate: DateTime(now.year - 1),
          lastDate: DateTime(now.year + 2, 12, 31),
          holidays: holidays,
        ),
      ),
    );
    if (range == null || !mounted) return;
    if (range.start.year != range.end.year) {
      message(context, 'Pilih rentang dalam tahun yang sama.');
      return;
    }
    final yearChanged = start.year != range.start.year;
    setState(() {
      start = range.start;
      end = range.end;
      workdays = null;
      key = randomId();
    });
    if (yearChanged) {
      await load();
    } else {
      await preview();
    }
  }

  Future<void> chooseAttendanceDate() async {
    final now = DateUtils.dateOnly(widget.session.wibNow);
    final selected = await showDatePicker(
      context: context,
      initialDate: start,
      lastDate: now,
      firstDate: DateTime(now.year - 1),
    );
    if (selected == null || !mounted) return;
    setState(() {
      start = end = selected;
      attendanceDatePicked = true;
      checkoutNextDay = false;
      proposedEntry = proposedExit = null;
      key = randomId();
    });
  }

  DateTime get checkoutDate => checkoutNextDay
      ? DateTime(start.year, start.month, start.day + 1)
      : start;

  String clockStamp(DateTime date, TimeOfDay time) =>
      '${dateKey(date)}T${timeKey(time)}:00+07:00';

  Future<void> chooseCorrectionTime(bool entry) async {
    final choice = await showWheelTimePicker(
      context: context,
      initialTime:
          (entry ? proposedEntry : proposedExit) ??
          TimeOfDay(hour: entry ? 8 : 17, minute: 0),
    );
    if (choice == null || !mounted) return;
    setState(() {
      if (entry) {
        proposedEntry = choice;
      } else {
        proposedExit = choice;
      }
      key = randomId();
    });
  }

  Future<void> submit() async {
    if (!form.currentState!.validate() || busy) {
      return;
    }
    if (type == 'koreksi' &&
        (!attendanceDatePicked ||
            (proposedEntry == null && proposedExit == null))) {
      message(
        context,
        'Pilih tanggal presensi dan isi Clock In atau Clock Out.',
      );
      return;
    }
    if (end.isBefore(start)) {
      message(context, 'Tanggal selesai tidak boleh sebelum tanggal mulai.');
      return;
    }
    if ((hourly || type == 'lembur') && minutes <= 0) {
      message(context, 'Jam selesai harus setelah jam mulai.');
      return;
    }
    if (type == 'sakit' && file == null) {
      message(context, 'Lampirkan surat dokter PDF.');
      return;
    }
    if (type == 'klaim' && file == null) {
      message(context, 'Lampirkan bukti transaksi.');
      return;
    }
    if (type == 'cuti' && leaveTypeId == null) {
      message(context, 'Pilih jenis cuti yang aktif.');
      return;
    }
    if (type == 'cuti' && (workdays == null || workdays!.isEmpty)) {
      message(context, 'Tidak ada jadwal kerja pada periode ini.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.session.api.send(
        'requests',
        method: 'POST',
        key: key,
        upload: cachedAttachment,
        attachmentName: file?.name,
        uploads: correctionFiles,
        timeout: Duration(seconds: correctionFiles.isEmpty ? 30 : 90),
        body: {
          'type': type,
          'start_date': dateKey(start),
          'end_date': dateKey(
            hourly || type == 'lembur' || type == 'klaim' ? start : end,
          ),
          'reason': reason.text.trim(),
          if (type == 'lembur') 'duration': minutes,
          if (type == 'klaim')
            'amount': amount.text.replaceAll(RegExp(r'[^0-9]'), ''),
          'details': {
            'duration_mode': hourly ? 'hours' : 'full_day',
            if (type == 'cuti') 'leave_type_id': leaveTypeId,
            if (widget.adjustRecordedClock case final adjustment?)
              'adjust_recorded_clock': adjustment,
            if (proposedEntry != null)
              'proposed_check_in': clockStamp(start, proposedEntry!),
            if (proposedExit != null)
              'proposed_check_out': clockStamp(checkoutDate, proposedExit!),
            if (hourly || type == 'lembur') ...{
              'start_time': timeKey(from),
              'end_time': timeKey(to),
            },
            if (replacement != null) 'replacement_employee_id': replacement,
          },
        },
      );
      if (mounted) {
        message(context, 'Pengajuan berhasil dikirim.');
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => error = e.toString());
      }
    } finally {
      if (mounted) {
        setState(() => busy = false);
      }
    }
  }

  Widget pickerTheme(BuildContext context, Widget? child) => Theme(
    data: Theme.of(
      context,
    ).copyWith(colorScheme: Theme.of(context).colorScheme),
    child: child!,
  );

  String get formTitle => switch (type) {
    'cuti' => 'Ajukan cuti',
    'sakit' => 'Ajukan sakit',
    'izin' => 'Ajukan izin',
    'lembur' => 'Ajukan lembur',
    _ => 'Ajukan klaim',
  };

  bool get hasEndDate => !['lembur', 'klaim'].contains(type) && !hourly;
  bool get requiresAttachment => type == 'sakit' || type == 'klaim';

  InputDecoration decoration({String? hint, IconData? icon}) => InputDecoration(
    hintText: hint,
    prefixIcon: icon == null ? null : Icon(icon, color: navy, size: 21),
    filled: true,
    fillColor: Colors.white,
    contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 12),
    enabledBorder: const OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: mobileBorder),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: const BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: palette.accent, width: 1.5),
    ),
  );

  Widget label(String text, {bool required = true}) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: Text.rich(
      TextSpan(
        text: text,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
        children: [
          if (required)
            const TextSpan(
              text: ' *',
              style: TextStyle(color: accentRed),
            ),
        ],
      ),
    ),
  );

  Widget field(String title, IconData icon, String value, VoidCallback tap) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label(title),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: navy,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              side: const BorderSide(color: mobileBorder),
              minimumSize: const Size.fromHeight(47),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            ),
            onPressed: busy ? null : tap,
            child: Row(
              children: [
                Icon(icon, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value,
                    style: const TextStyle(
                      fontFamily: 'Roboto',
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Icon(Icons.chevron_right, size: 16),
              ],
            ),
          ),
        ],
      );

  Widget twoFields(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) {
      final compact =
          constraints.maxWidth < 300 ||
          MediaQuery.textScalerOf(context).scale(1) > 1.3;
      if (compact) {
        return Column(children: [first, const SizedBox(height: 13), second]);
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 12),
          Expanded(child: second),
        ],
      );
    },
  );

  Widget durationBanner(String value) => Surface(
    color: palette.blush,
    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
    child: Text(
      value,
      style: TextStyle(color: palette.accent, fontWeight: FontWeight.w800),
    ),
  );

  Widget attachment() {
    final isSick = type == 'sakit';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        label(
          isSick
              ? 'Surat dokter'
              : requiresAttachment
              ? 'Bukti transaksi'
              : 'Lampiran (opsional)',
          required: requiresAttachment,
        ),
        Material(
          color: isSick ? palette.blush : Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: isSick ? palette.blush : mobileBorder),
          ),
          child: ListTile(
            dense: true,
            leading: Icon(
              isSick ? Icons.picture_as_pdf_outlined : Icons.attach_file,
              color: isSick ? palette.accent : navy,
            ),
            title: Text(
              file?.name ?? (isSick ? 'Pilih PDF' : 'Pilih file'),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              isSick ? 'Maks. 5 MB' : 'PDF, JPG atau PNG · maks. 5 MB',
            ),
            onTap: busy ? null : upload,
            trailing: file == null
                ? const Icon(Icons.chevron_right)
                : IconButton(
                    tooltip: 'Hapus lampiran',
                    onPressed: busy
                        ? null
                        : () => setState(() {
                            file = null;
                            if (cachedAttachment != null) {
                              deleteCachedFile(cachedAttachment!);
                            }
                            cachedAttachment = null;
                            key = randomId();
                          }),
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
      ],
    );
  }

  InputDecoration underlinedField(String caption, IconData icon) =>
      InputDecoration(
        labelText: caption,
        prefixIcon: Icon(icon, color: muted, size: 21),
        filled: false,
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        enabledBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: mobileBorder),
        ),
      );

  Widget compactDateField(
    String label,
    String? value,
    IconData icon,
    VoidCallback? action, {
    VoidCallback? clear,
    IconData trailingIcon = Icons.chevron_right,
  }) => Column(
    children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        leading: Icon(icon, color: muted, size: 21),
        title: Text(label, style: const TextStyle(color: muted, fontSize: 13)),
        subtitle: value == null
            ? null
            : Text(
                value,
                style: const TextStyle(
                  color: navy,
                  fontWeight: FontWeight.w700,
                ),
              ),
        trailing: clear == null
            ? Icon(trailingIcon, color: muted, size: 20)
            : IconButton(
                tooltip: 'Hapus $label',
                onPressed: clear,
                icon: const Icon(Icons.close, color: muted, size: 20),
              ),
        onTap: action,
      ),
      const Divider(height: 1, color: mobileBorder, indent: 44),
    ],
  );

  Widget compactAttachments(bool leave) {
    final names = leave
        ? [if (file != null) file!.name]
        : correctionFiles.map((file) => file.name).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            leave ? 'Unggah file' : 'Lampiran',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 9),
          for (final (index, name) in names.indexed)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.attach_file, color: muted),
              title: Text(name, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: 'Hapus lampiran',
                icon: const Icon(Icons.close, size: 19),
                onPressed: () => setState(() {
                  if (leave) {
                    deleteCachedFile(cachedAttachment!);
                    file = null;
                    cachedAttachment = null;
                  } else {
                    deleteCachedFile(correctionFiles.removeAt(index));
                  }
                  key = randomId();
                }),
              ),
            ),
          if (names.length < (leave ? 1 : 5))
            OutlinedButton(
              onPressed: upload,
              style: OutlinedButton.styleFrom(
                minimumSize: Size(leave ? 42 : 72, leave ? 42 : 64),
                padding: EdgeInsets.zero,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                side: const BorderSide(color: mobileBorder),
              ),
              child: const Tooltip(
                message: 'Tambah lampiran',
                child: Icon(Icons.add),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            leave
                ? 'PDF, JPG, atau PNG. Maksimal 10 MB.'
                : 'Maksimal 5 file, masing-masing 10 MB. Format PDF, JPG, PNG, XLSX, XLS, DOCX, DOC, CSV, TXT, PPT, atau PPTX.',
            style: const TextStyle(fontSize: 12, color: muted),
          ),
        ],
      ),
    );
  }

  Future<void> chooseLeaveType() async {
    final id = await showSearchableChoice<int>(
      context: context,
      title: 'Pilih jenis cuti',
      searchHint: 'Cari jenis cuti',
      options: [
        for (final option in leaveTypes!)
          (
            id: option['id'] as int,
            name: option['name'] as String,
            subtitle: null,
          ),
      ],
      selected: leaveTypeId,
    );
    if (id == null || !mounted) return;
    setState(() {
      leaveTypeId = id;
      key = randomId();
    });
  }

  Future<void> chooseDelegate() async {
    final id = await showSearchableChoice<int>(
      context: context,
      title: 'Pilih delegasi',
      searchHint: 'Cari nama atau ID pegawai',
      options: [
        (id: -1, name: 'Tanpa delegasi', subtitle: null),
        for (final person in coworkers)
          (
            id: person['id'] as int,
            name: person['name'] as String,
            subtitle: person['nip'] == null ? null : 'ID ${person['nip']}',
          ),
      ],
      selected: replacement ?? -1,
    );
    if (id == null || !mounted) return;
    setState(() {
      replacement = id == -1 ? null : id;
      key = randomId();
    });
  }

  Widget compactRequestForm(bool leave) {
    final selectedBalance = balance;
    final sameDay = dateKey(start) == dateKey(end);
    final dates = sameDay
        ? shortDate(start)
        : '${shortDate(start)} - ${shortDate(end)}';
    String timeLabel(DateTime date, TimeOfDay value) =>
        '${shortDate(date)} - ${timeKey(value)} WIB';
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          title: Text(leave ? 'Pengajuan Cuti' : 'Pengajuan Absensi'),
          centerTitle: true,
          backgroundColor: leave ? Colors.transparent : mobileBackground,
          foregroundColor: leave ? palette.onFill : navy,
          flexibleSpace: leave ? const PaletteHeaderBackground() : null,
          surfaceTintColor: Colors.transparent,
          scrolledUnderElevation: 0,
          systemOverlayStyle: leave ? palette.headerOverlay : null,
        ),
        body: Form(
          key: form,
          onChanged: () => key = randomId(),
          child: IgnorePointer(
            ignoring: busy,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(17, 9, 17, 24),
              children: [
                if (leave) ...[
                  if (leaveTypes?.isNotEmpty == true)
                    compactDateField(
                      'Jenis cuti',
                      leaveTypes!.firstWhere(
                            (option) => option['id'] == leaveTypeId,
                            orElse: () => {},
                          )['name']
                          as String?,
                      Icons.work_outline,
                      chooseLeaveType,
                      trailingIcon: Icons.keyboard_arrow_down,
                    )
                  else if (leaveTypes == null && error != null)
                    TextButton(
                      onPressed: load,
                      child: const Text('Muat ulang jenis cuti'),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        leaveTypes == null
                            ? 'Memuat jenis cuti...'
                            : 'Belum ada jenis cuti aktif.',
                      ),
                    ),
                  compactDateField(
                    'Pilih tanggal',
                    dates,
                    Icons.calendar_today_outlined,
                    chooseLeaveRange,
                  ),
                  if (workdays != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(44, 8, 0, 0),
                      child: Text(
                        [
                          'Diajukan ${workdays!.length} hari kerja',
                          if (selectedBalance != null) ...[
                            'Jatah ${selectedBalance['granted_days']} hari',
                            'Sisa ${selectedBalance['remaining_days']} hari',
                          ],
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: muted),
                      ),
                    ),
                ] else ...[
                  compactDateField(
                    'Tanggal presensi *',
                    attendanceDatePicked ? shortDate(start) : null,
                    Icons.calendar_today_outlined,
                    widget.adjustRecordedClock == null
                        ? chooseAttendanceDate
                        : null,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Jam yang diajukan',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final option in const [
                        ('in', 'Clock In saja'),
                        ('out', 'Clock Out saja'),
                        ('both', 'Keduanya'),
                      ])
                        if (widget.adjustRecordedClock == null ||
                            correctionMode == option.$1)
                          ChoiceChip(
                            label: Text(option.$2),
                            selected: correctionMode == option.$1,
                            onSelected: (_) => setState(() {
                              correctionMode = option.$1;
                              if (correctionMode == 'in') {
                                proposedExit = null;
                                checkoutNextDay = false;
                              } else if (correctionMode == 'out') {
                                proposedEntry = null;
                              }
                              error = null;
                              key = randomId();
                            }),
                          ),
                    ],
                  ),
                  if (widget.adjustRecordedClock != null)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        'Jam yang tercatat akan dikoreksi setelah admin menyetujui pengajuan.',
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ),
                  if (correctionMode != 'out')
                    compactDateField(
                      'Clock In',
                      proposedEntry == null
                          ? null
                          : timeLabel(start, proposedEntry!),
                      Icons.login,
                      () => attendanceDatePicked
                          ? chooseCorrectionTime(true)
                          : message(
                              context,
                              'Pilih tanggal presensi terlebih dahulu.',
                            ),
                      clear: proposedEntry == null
                          ? null
                          : () => setState(() {
                              proposedEntry = null;
                              key = randomId();
                            }),
                    ),
                  if (correctionMode != 'in')
                    compactDateField(
                      'Clock Out',
                      proposedExit == null
                          ? null
                          : timeLabel(checkoutDate, proposedExit!),
                      Icons.logout,
                      () => attendanceDatePicked
                          ? chooseCorrectionTime(false)
                          : message(
                              context,
                              'Pilih tanggal presensi terlebih dahulu.',
                            ),
                      clear: proposedExit == null
                          ? null
                          : () => setState(() {
                              proposedExit = null;
                              checkoutNextDay = false;
                              key = randomId();
                            }),
                    ),
                  if (proposedExit != null &&
                      start.isBefore(DateUtils.dateOnly(widget.session.wibNow)))
                    CheckboxListTile(
                      value: checkoutNextDay,
                      title: const Text(
                        'Clock Out pada hari berikutnya',
                        style: TextStyle(fontSize: 13),
                      ),
                      onChanged: (value) => setState(() {
                        checkoutNextDay = value ?? false;
                        key = randomId();
                      }),
                    ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(44, 8, 0, 0),
                    child: Text(
                      'Ajukan Clock In saja, Clock Out saja, atau keduanya. Isi hanya jam yang belum tercatat.',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                TextFormField(
                  controller: reason,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 200,
                  decoration: underlinedField('Alasan', Icons.notes),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Alasan wajib diisi.'
                      : null,
                ),
                if (leave) ...[
                  compactDateField(
                    'Delegasi ke (opsional)',
                    coworkers.firstWhere(
                              (person) => person['id'] == replacement,
                              orElse: () => {},
                            )['name']
                            as String? ??
                        'Tanpa delegasi',
                    Icons.person_outline,
                    chooseDelegate,
                    trailingIcon: Icons.keyboard_arrow_down,
                  ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(44, 7, 0, 0),
                    child: Text(
                      'Pilih rekan kerja yang menggantikan tugas selama Anda cuti.',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ),
                ],
                compactAttachments(leave),
                if (error != null)
                  Text(error!, style: const TextStyle(color: accentRed)),
                if (leave) ...[
                  const SizedBox(height: 12),
                  PaletteAction(
                    onPressed: busy ? null : submit,
                    child: busy
                        ? const BouncingDots(dotSize: 6)
                        : const Text('Kirim pengajuan'),
                  ),
                ],
              ],
            ),
          ),
        ),
        bottomNavigationBar: leave
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(17, 8, 17, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PaletteAction(
                      onPressed: busy ? null : submit,
                      child: busy
                          ? const BouncingDots(dotSize: 6)
                          : const Text('Kirim'),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: busy ? null : () => Navigator.pop(context),
                      child: const Text('Batal'),
                    ),
                  ],
                ),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (type == 'cuti' || type == 'koreksi') {
      return compactRequestForm(type == 'cuti');
    }
    final startField = field(
      switch (type) {
        'lembur' => 'Tanggal lembur',
        'klaim' => 'Tanggal transaksi',
        'izin' when hourly => 'Tanggal izin',
        _ => 'Tanggal mulai',
      },
      Icons.calendar_today_outlined,
      shortDate(start),
      () => date(true),
    );
    final endField = field(
      'Tanggal selesai',
      Icons.event_outlined,
      shortDate(end),
      () => date(false),
    );
    final (reasonLabel, reasonHint) = switch (type) {
      'lembur' => ('Pekerjaan', 'Jelaskan pekerjaan lembur'),
      'sakit' => ('Keterangan', 'Jelaskan kondisi kesehatan'),
      'izin' => ('Alasan', 'Tulis alasan izin'),
      'cuti' => ('Alasan', 'Tulis alasan cuti'),
      _ => ('Keterangan', 'Tuliskan keterangan pengajuan'),
    };
    return Scaffold(
      appBar: AppBar(
        title: Text(
          formTitle,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        flexibleSpace: const PaletteHeaderBackground(),
        foregroundColor: palette.onFill,
        systemOverlayStyle: palette.headerOverlay,
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(17, 16, 17, 20),
          child: Form(
            key: form,
            onChanged: () => key = randomId(),
            child: IgnorePointer(
              ignoring: busy,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  startField,
                  if (hasEndDate) ...[const SizedBox(height: 14), endField],
                  if (type == 'izin') ...[
                    const SizedBox(height: 13),
                    MobileFilters(
                      labels: const ['Sehari penuh', 'Beberapa jam'],
                      selected: hourly ? 1 : 0,
                      onChanged: (value) => setState(() {
                        hourly = value == 1;
                        key = randomId();
                      }),
                    ),
                  ],
                  if (type == 'lembur' || hourly) ...[
                    const SizedBox(height: 14),
                    twoFields(
                      field(
                        'Jam mulai',
                        Icons.schedule,
                        '${timeKey(from).replaceAll(':', '.')} WIB',
                        () => time(true),
                      ),
                      field(
                        'Jam selesai',
                        Icons.schedule,
                        '${timeKey(to).replaceAll(':', '.')} WIB',
                        () => time(false),
                      ),
                    ),
                    const SizedBox(height: 11),
                    durationBanner(
                      minutes > 0
                          ? 'Durasi ${durationLabel(minutes)}'
                          : 'Jam selesai harus setelah jam mulai',
                    ),
                  ],
                  const SizedBox(height: 17),
                  if (type == 'klaim') ...[
                    label('Nominal'),
                    TextFormField(
                      controller: amount,
                      keyboardType: TextInputType.number,
                      decoration: decoration(hint: 'Rp 0'),
                      validator: (v) =>
                          (int.tryParse(
                                    v?.replaceAll(RegExp(r'[^0-9]'), '') ?? '',
                                  ) ??
                                  0) <=
                              0
                          ? 'Masukkan nominal yang valid.'
                          : null,
                    ),
                    const SizedBox(height: 15),
                  ],
                  label(reasonLabel),
                  TextFormField(
                    controller: reason,
                    minLines: 3,
                    maxLines: 4,
                    maxLength: 200,
                    decoration: decoration(hint: reasonHint),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Keterangan wajib diisi.'
                        : null,
                  ),
                  const SizedBox(height: 10),
                  attachment(),
                  const SizedBox(height: 18),
                  Surface(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        const Icon(Icons.person_outline, size: 21),
                        const SizedBox(width: 9),
                        Expanded(
                          child: Text(
                            approver?['name'] == null
                                ? 'Persetujuan mengikuti kantor penempatan'
                                : 'Persetujuan · ${approver!['name']}',
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Text(
                        error!,
                        style: const TextStyle(color: accentRed),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(17, 8, 17, 12),
        child: PaletteAction(
          onPressed: busy ? null : submit,
          child: busy
              ? const BouncingDots(dotSize: 6)
              : const Text('Kirim pengajuan'),
        ),
      ),
    );
  }
}

class RejectionReason extends StatelessWidget {
  final String? reason;
  const RejectionReason({super.key, this.reason});

  @override
  Widget build(BuildContext context) {
    final note = reason?.trim() ?? '';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xfffff1f2),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xfffecdd3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.info_outline, size: 18, color: Color(0xffb4233a)),
              SizedBox(width: 7),
              Expanded(
                child: Text(
                  'Alasan penolakan Admin SDM',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xffb4233a),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            note.isEmpty ? 'Tidak ada alasan penolakan yang dicatat.' : note,
            style: const TextStyle(color: Color(0xff8f2638), height: 1.5),
          ),
        ],
      ),
    );
  }
}
