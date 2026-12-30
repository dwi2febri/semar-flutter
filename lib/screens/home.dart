import 'home_banners.dart';
import '../core/attendance_location.dart';
import '../core/browser_location.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import '../core/api_image.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import '../core/api.dart';
import '../core/ui.dart';
import 'requests.dart';
import 'records.dart';
import 'attendance.dart';
import 'employees.dart';
import 'face_registration.dart';
import 'theme_settings.dart';
import 'profile_support.dart';

class HomeScreen extends StatefulWidget {
  final Session session;
  const HomeScreen({super.key, required this.session});
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

enum _HomeTab { dashboard, employees, history, requests, profile }

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  _HomeTab tab = _HomeTab.dashboard;
  _HomeTab _tabBeforeProfile = _HomeTab.dashboard;
  int dashboardRevision = 0;
  int requestsRevision = 0;
  int historyRevision = 0;
  bool calendarOpen = false;
  bool overtimeOpen = false;
  bool _requestedLocationPermission = false;
  DateTime? _pausedAt;
  bool _refreshingAfterResume = false;

  bool requestLocationPermissionOnce() {
    if (_requestedLocationPermission) return false;
    _requestedLocationPermission = true;
    return true;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.session.promptEnrollment &&
        !widget.session.registrationComplete) {
      widget.session.promptEnrollment = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => FaceRegistrationScreen(session: widget.session),
            ),
          );
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pausedAt = widget.session.wibNow;
    } else if (state == AppLifecycleState.resumed) {
      final pausedAt = _pausedAt;
      _pausedAt = null;
      if (pausedAt == null) return;
      unawaited(refreshAfterResume());
    }
  }

  Future<void> refreshAfterResume() async {
    if (_refreshingAfterResume) return;
    _refreshingAfterResume = true;
    try {
      await widget.session.refresh();
      if (mounted) {
        setState(() {
          dashboardRevision++;
          requestsRevision++;
          historyRevision++;
        });
      }
    } catch (_) {
      // Keep the current screen if the device resumes without connectivity.
    } finally {
      _refreshingAfterResume = false;
    }
  }

  void selectTab(_HomeTab index) => setState(() {
    if (index == _HomeTab.profile) {
      if (tab != _HomeTab.profile) _tabBeforeProfile = tab;
      tab = _HomeTab.profile;
      return;
    }
    tab = index;
    calendarOpen = false;
    overtimeOpen = false;
    if (index == _HomeTab.requests) requestsRevision++;
    if (index == _HomeTab.history) historyRevision++;
  });

  void closeProfile() => setState(() => tab = _tabBeforeProfile);

  Widget notificationAction() => IconButton(
    tooltip: 'Notifikasi',
    onPressed: () => Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RecordsScreen(
          session: widget.session,
          kind: 'notifications',
          title: 'Notifikasi',
        ),
      ),
    ),
    icon: const Icon(Icons.notifications_none_rounded),
  );

  @override
  Widget build(BuildContext context) {
    final name = widget.session.employee['name']?.toString().trim() ?? '';
    final palette = AppPalette.of(context);
    final hour = widget.session.wibNow.hour;
    final greeting = switch (hour) {
      < 11 => 'Selamat pagi',
      < 15 => 'Selamat siang',
      < 18 => 'Selamat sore',
      _ => 'Selamat malam',
    };
    final profileOpen = tab == _HomeTab.profile;
    return PopScope(
      canPop: !profileOpen && !calendarOpen && !overtimeOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (profileOpen) {
          closeProfile();
        } else if (calendarOpen || overtimeOpen) {
          selectTab(tab);
        }
      },
      child: Scaffold(
        extendBody: true,
        backgroundColor: Colors.white,
        appBar: profileOpen
            ? AppBar(
                centerTitle: true,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                flexibleSpace: const PaletteHeaderBackground(),
                foregroundColor: palette.onFill,
                systemOverlayStyle: palette.headerOverlay,
                leading: IconButton(
                  tooltip: 'Tutup profil',
                  icon: const Icon(Icons.close_rounded),
                  onPressed: closeProfile,
                ),
                title: const Text(
                  'Profil',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                ),
                actions: [notificationAction(), const SizedBox(width: 5)],
              )
            : tab == _HomeTab.dashboard && calendarOpen
            ? AppBar(
                toolbarHeight: 52,
                backgroundColor: Colors.white,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                systemOverlayStyle: SystemUiOverlayStyle.dark,
                titleSpacing: 0,
                centerTitle: false,
                leading: BackButton(
                  onPressed: () => selectTab(_HomeTab.dashboard),
                ),
                title: const Brand(width: 112),
                bottom: const PreferredSize(
                  preferredSize: Size.fromHeight(1),
                  child: Divider(height: 1),
                ),
              )
            : tab != _HomeTab.dashboard
            ? AppBar(
                automaticallyImplyLeading: false,
                centerTitle: false,
                toolbarHeight: 56,
                backgroundColor: panel,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                systemOverlayStyle: SystemUiOverlayStyle.dark,
                title: Text(
                  switch (tab) {
                    _HomeTab.employees => 'Karyawan',
                    _HomeTab.history => 'Riwayat Kehadiran',
                    _ => overtimeOpen ? 'Lembur' : 'Pengajuan',
                  },
                  style: const TextStyle(
                    fontSize: 22,
                    letterSpacing: -.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              )
            : AppBar(
                toolbarHeight: 68,
                titleSpacing: 16,
                backgroundColor: Colors.transparent,
                surfaceTintColor: Colors.transparent,
                scrolledUnderElevation: 0,
                flexibleSpace: const PaletteHeaderBackground(),
                foregroundColor: palette.onFill,
                systemOverlayStyle: palette.headerOverlay,
                title: Row(
                  children: [
                    InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => selectTab(_HomeTab.profile),
                      child: EmployeeAvatar(
                        session: widget.session,
                        name: name,
                        radius: 21,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            greeting,
                            style: TextStyle(
                              color: palette.onFill,
                              fontSize: 12,
                            ),
                          ),
                          Text(
                            name.isEmpty ? 'Pegawai' : name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: palette.onFill,
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                actions: [notificationAction(), const SizedBox(width: 8)],
              ),
        body: IndexedStack(
          index: tab.index,
          children: [
            if (calendarOpen)
              RecordsBody(session: widget.session, kind: 'calendar')
            else
              Dashboard(
                refreshVersion: dashboardRevision,
                session: widget.session,
                onAttendanceRecorded: () => setState(() => historyRevision++),
                requestLocationPermissionOnce: requestLocationPermissionOnce,
                openRequests: () => selectTab(_HomeTab.requests),
                openHistory: () => selectTab(_HomeTab.history),
                openCalendar: () => setState(() => calendarOpen = true),
                openOvertime: () => setState(() {
                  tab = _HomeTab.requests;
                  overtimeOpen = true;
                  requestsRevision++;
                }),
              ),
            EmployeeDirectory(
              session: widget.session,
              active: tab == _HomeTab.employees,
            ),
            RecordsBody(
              session: widget.session,
              kind: 'history',
              refreshVersion: historyRevision,
            ),
            RequestsBody(
              session: widget.session,
              refreshVersion: requestsRevision,
              overtimeOnly: overtimeOpen,
            ),
            ProfileBody(session: widget.session),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
            child: DecoratedBox(
              key: const ValueKey('floating-bottom-menu'),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xfff1eff1)),
                borderRadius: BorderRadius.circular(22),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1b23101a),
                    blurRadius: 15,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Material(
                color: Colors.transparent,
                child: Row(
                  children: [
                    for (final (index, label, icon) in const [
                      (_HomeTab.dashboard, 'Beranda', Icons.home_outlined),
                      (
                        _HomeTab.employees,
                        'Karyawan',
                        Icons.people_outline_rounded,
                      ),
                      (
                        _HomeTab.requests,
                        'Pengajuan',
                        Icons.description_outlined,
                      ),
                      (_HomeTab.history, 'Riwayat', Icons.history_rounded),
                      (_HomeTab.profile, 'Profil', Icons.person_outline),
                    ])
                      Expanded(
                        child: _BottomTabButton(
                          label: label,
                          icon: icon,
                          selected: tab == index,
                          prominent: index == _HomeTab.requests,
                          onTap: () => selectTab(index),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomTabButton extends StatelessWidget {
  const _BottomTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.prominent,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final bool prominent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final color = selected ? palette.accent : muted;

    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: prominent
                    ? BoxDecoration(
                        shape: BoxShape.circle,
                        color: palette.primary,
                        gradient: palette.fillGradient,
                      )
                    : null,
                alignment: Alignment.center,
                child: Icon(
                  icon,
                  size: prominent ? 22 : 21,
                  color: prominent ? palette.onFill : color,
                ),
              ),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class Dashboard extends StatefulWidget {
  final Session session;
  final int refreshVersion;
  final VoidCallback? onAttendanceRecorded;
  final VoidCallback openRequests, openHistory, openCalendar, openOvertime;
  final bool Function() requestLocationPermissionOnce;
  const Dashboard({
    super.key,
    required this.session,
    this.refreshVersion = 0,
    this.onAttendanceRecorded,
    required this.openRequests,
    required this.openHistory,
    required this.openCalendar,
    required this.openOvertime,
    required this.requestLocationPermissionOnce,
  });
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  static const _curveHeight = 108.0;
  static const _collapsedCurveHeight = 16.0;
  final _scroll = ScrollController();
  late Future<Json> future;
  Position? gps;
  String? gpsError;
  bool locating = false;
  DateTime get now => widget.session.wibNow;
  String loadedDay = '';
  @override
  void initState() {
    super.initState();
    future = load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant Dashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (loadedDay != dateKey(now) ||
        oldWidget.refreshVersion != widget.refreshVersion) {
      future = load();
    }
  }

  int bannerRevision = 0;

  Future<Json> load() async {
    bannerRevision++;
    final api = widget.session.api;
    final day = dateKey(now);
    loadedDay = day;
    final results =
        await Future.wait([
          api.send('me/schedule?from=$day&to=$day'),
          api.send(
            'attendance/history?from=${dateKey(now.subtract(const Duration(days: 30)))}&to=$day',
          ),
          loadOfficeLocations(),
          api.send('announcements'),
        ], eagerError: true).timeout(
          const Duration(seconds: 15),
          onTimeout: () =>
              throw ApiException('Beranda belum dapat dimuat. Coba lagi.', 0),
        );
    return {
      'schedule': results[0]['data'],
      'active_overnight_shift': results[0]['active_overnight_shift'],
      'history': results[1]['data'],
      'locations': results[2]['data'],
      'default_office': results[2]['default_office'],
      'announcements': results[3]['data'],
    };
  }

  Future<Json> loadOfficeLocations() async {
    final result = await widget.session.api.send('me/attendance-locations');
    if (mounted && (result['data'] as List).isNotEmpty) {
      unawaited(locate(automatic: true));
    }
    return result;
  }

  Future<void> locate({bool automatic = false}) async {
    if (locating) return;
    setState(() {
      locating = true;
      gpsError = null;
      if (kIsWeb) gps = null;
    });
    try {
      if (!kIsWeb) {
        if (!await Geolocator.isLocationServiceEnabled()) {
          throw ApiException('Aktifkan layanan lokasi perangkat.', 0);
        }
        var permission = await Geolocator.checkPermission();
        if (!mounted) return;
        if (permission == LocationPermission.denied &&
            (!automatic || widget.requestLocationPermissionOnce())) {
          if (!automatic) widget.requestLocationPermissionOnce();
          permission = await Geolocator.requestPermission();
        }
        if (!mounted) return;
        if (![
          LocationPermission.always,
          LocationPermission.whileInUse,
        ].contains(permission)) {
          throw ApiException(
            permission == LocationPermission.deniedForever
                ? 'Aktifkan izin lokasi di pengaturan perangkat.'
                : 'Izin lokasi diperlukan. Ketuk Periksa radius.',
            0,
          );
        }
      }
      final position = kIsWeb
          ? await browserPreviewPosition(automatic: automatic)
          : await previewPosition();
      if (mounted) setState(() => gps = position);
    } on ApiException catch (error) {
      if (mounted) setState(() => gpsError = error.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => gpsError = 'GPS belum menemukan posisi. Coba periksa lagi.',
        );
      }
    } catch (exception) {
      if (mounted) {
        setState(() => gpsError = locationFailureMessage(exception));
      }
    } finally {
      if (mounted) setState(() => locating = false);
    }
  }

  ({double distance, double radius})? officeRadius(List<Map> locations) {
    final position = gps;
    if (position == null) return null;
    ({double distance, double radius})? nearest;
    ({double distance, double radius})? inside;
    for (final item in locations) {
      final location = item['location'] as Map?;
      if (location == null) continue;
      final latitude = double.tryParse('${location['latitude']}');
      final longitude = double.tryParse('${location['longitude']}');
      final radius = double.tryParse('${location['radius_m']}');
      if (latitude == null ||
          longitude == null ||
          radius == null ||
          radius <= 0) {
        continue;
      }
      final distance = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        latitude,
        longitude,
      );
      final match = (distance: distance, radius: radius);
      if (nearest == null || distance < nearest.distance) nearest = match;
      if (distance <= radius &&
          (inside == null || distance < inside.distance)) {
        inside = match;
      }
    }
    return inside ?? nearest;
  }

  String distanceLabel(double distance) => distance < 1000
      ? '${distance.round()} m'
      : '${(distance / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

  void open(String title, String kind) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) =>
          RecordsScreen(session: widget.session, kind: kind, title: title),
    ),
  );
  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      try {
        await widget.session.refresh();
      } catch (error) {
        if (context.mounted) message(context, error);
        return;
      }
      if (!mounted) return;
      setState(() => future = load());
      try {
        await future;
      } catch (_) {
        // The dashboard renders the request error and the retry action.
      }
    },
    child: Stack(
      children: [
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: ListenableBuilder(
            listenable: _scroll,
            builder: (context, _) {
              final offset = _scroll.hasClients ? _scroll.offset : 0.0;
              final palette = AppPalette.of(context);
              return SizedBox(
                key: const ValueKey('dashboard-header-curve'),
                height: (_curveHeight - offset).clamp(
                  _collapsedCurveHeight,
                  _curveHeight,
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.primary,
                    gradient: palette.fillGradient,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(16),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        ListView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(
            15,
            4,
            15,
            18 + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            FutureBuilder<Json>(
              key: ValueKey(loadedDay),
              future: future,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Column(
                    children: [
                      Empty(snapshot.error.toString()),
                      TextButton(
                        onPressed: () => setState(() => future = load()),
                        child: const Text('Coba lagi'),
                      ),
                    ],
                  );
                }
                if (!snapshot.hasData) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: BouncingDots(color: AppPalette.of(context).onFill),
                    ),
                  );
                }
                final data = snapshot.data!;
                final schedules = data['schedule'] as List;
                final history = data['history'] as List;
                final schedule = schedules.firstOrNull as Map?;
                final activeShift = data['active_overnight_shift'] as Map?;
                final shiftExpiry = DateTime.tryParse(
                  activeShift?['expires_at']?.toString() ?? '',
                );
                final overnightShift =
                    shiftExpiry != null &&
                        !now
                            .subtract(const Duration(hours: 7))
                            .isAfter(shiftExpiry)
                    ? activeShift
                    : null;
                final attendance = history.cast<Map>().where((row) {
                  final value = row['work_date']?.toString() ?? '';
                  return value.startsWith(dateKey(now));
                }).firstOrNull;
                final recent = history
                    .cast<Map>()
                    .where(
                      (row) =>
                          row['check_in_at'] != null ||
                          row['check_out_at'] != null,
                    )
                    .firstOrNull;
                final locations = (data['locations'] as List).cast<Map>();
                final radius = officeRadius(locations);
                return Column(
                  children: [
                    attendanceCard(
                      schedule,
                      attendance,
                      overnightShift: overnightShift,
                      radius: radius,
                      hasLocations: locations.isNotEmpty,
                    ),
                    const SizedBox(height: 12),
                    GridView(
                      primary: false,
                      padding: EdgeInsets.zero,
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 4,
                        mainAxisExtent:
                            72 *
                            MediaQuery.textScalerOf(
                              context,
                            ).scale(1).clamp(1, 4),
                      ),
                      children: [
                        _tile(
                          'business-trip',
                          'Cuti',
                          const Color(0xffc76685),
                          () => request('cuti'),
                        ),
                        _tile(
                          'hospital',
                          'Sakit',
                          const Color(0xff6286c8),
                          () => request('sakit'),
                        ),
                        _tile(
                          'policy',
                          'Izin',
                          const Color(0xffb47d43),
                          () => request('izin'),
                        ),
                        _tile(
                          'overtime',
                          'Lembur',
                          const Color(0xff9273c6),
                          widget.openOvertime,
                        ),
                        _tile(
                          'reimbursement',
                          'Klaim',
                          const Color(0xff4e9273),
                          () => request('klaim'),
                        ),
                        _tile(
                          'calendar',
                          'Kalender',
                          const Color(0xff438e99),
                          widget.openCalendar,
                        ),
                        _tile(
                          'time',
                          'Absensi',
                          const Color(0xffb56a9f),
                          () => request('koreksi'),
                        ),
                        _tile(
                          'menu',
                          'Menu',
                          const Color(0xff627bad),
                          showAllMenus,
                        ),
                      ],
                    ),
                    const Divider(height: 20, color: mobileBorder),
                    HomeBannerSlider(
                      session: widget.session,
                      refreshVersion: bannerRevision,
                    ),
                    const SizedBox(height: 2),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Aktivitas terakhir',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    activityRow(recent),
                    const SizedBox(height: 15),
                    if (!widget.session.registrationComplete) ...[
                      Surface(
                        color: const Color(0xfffff3df),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Lengkapi pendaftaran wajah',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Diperlukan sebelum mencatat absensi. Data wajah didaftarkan melalui kamera perangkat.',
                            ),
                            TextButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => FaceRegistrationScreen(
                                    session: widget.session,
                                  ),
                                ),
                              ),
                              child: const Text('Daftarkan wajah'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    if (widget.session.profile['initial_password'] == true) ...[
                      Surface(
                        child: Row(
                          children: [
                            const Icon(Icons.lock_outline, color: teal),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Text(
                                'Anda masih menggunakan kata sandi awal.',
                                style: TextStyle(fontSize: 13),
                              ),
                            ),
                            TextButton(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      PasswordScreen(session: widget.session),
                                ),
                              ),
                              child: const Text('Ubah'),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),
                    ],
                    const SizedBox(height: 12),
                    MobileCard(
                      raised: true,
                      padding: EdgeInsets.zero,
                      child: ListTile(
                        onTap: () => open('Pengumuman', 'announcements'),
                        leading: const Icon(
                          Icons.campaign_outlined,
                          color: teal,
                          size: 27,
                        ),
                        title: const Text(
                          'Pengumuman',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          (data['announcements'] as List)
                                  .firstOrNull?['body'] ??
                              (data['announcements'] as List)
                                  .firstOrNull?['title'] ??
                              'Belum ada pengumuman.',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ],
    ),
  );

  Widget activityRow(Map? recent) {
    if (recent == null) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: Text(
          'Belum ada aktivitas absensi.',
          style: TextStyle(color: muted),
        ),
      );
    }
    final checkedOut = recent['check_out_at'] != null;
    final timestamp = DateTime.tryParse(
      (recent['check_out_at'] ?? recent['check_in_at']).toString(),
    );
    final time = timestamp?.toUtc().add(const Duration(hours: 7));
    return ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      onTap: widget.openHistory,
      leading: const CircleAvatar(
        backgroundColor: Color(0xffe9f7eb),
        foregroundColor: Color(0xff23813c),
        child: Icon(Icons.check_circle_outline, size: 20),
      ),
      title: Text(
        checkedOut ? 'Clock Out' : 'Clock In',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      subtitle: time == null
          ? null
          : Text(
              '${weekdays[time.weekday - 1]}, ${time.day} ${months[time.month - 1]} · ${displayClock(timestamp)} WIB',
            ),
      trailing: const Icon(Icons.chevron_right, size: 20),
    );
  }

  Widget attendanceCard(
    Map? schedule,
    Map? attendance, {
    required Map? overnightShift,
    required ({double distance, double radius})? radius,
    required bool hasLocations,
  }) {
    final palette = AppPalette.of(context);
    final checkedInAt =
        overnightShift?['check_in_at'] ?? attendance?['check_in_at'];
    final shiftDay =
        DateTime.tryParse(overnightShift?['work_date']?.toString() ?? '') ??
        now;
    final checkedOutAt = overnightShift == null
        ? (attendance?['check_out_at'])
        : null;

    Future<void> openAttendance(bool checkout) async {
      final recorded = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) =>
              AttendanceScreen(session: widget.session, checkout: checkout),
        ),
      );
      if (mounted && recorded == true) {
        widget.onAttendanceRecorded?.call();
        setState(() => future = load());
      }
    }

    const actionShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(10)),
    );
    const actionText = TextStyle(
      fontFamily: 'Roboto',
      fontSize: 13,
      fontWeight: FontWeight.w800,
    );

    Widget clockButton({
      required bool checkout,
      required Object? recordedAt,
      required bool available,
    }) {
      final label = checkout ? 'Clock Out' : 'Clock In';
      if (recordedAt != null) {
        final time = displayClock(recordedAt);
        return Tooltip(
          message:
              '$label tercatat pukul $time WIB.${available ? ' Ketuk untuk mencatat lagi.' : ''}',
          child: OutlinedButton(
            onPressed: available ? () => openAttendance(checkout) : null,
            style: OutlinedButton.styleFrom(
              foregroundColor: palette.accent,
              disabledForegroundColor: palette.accent,
              side: BorderSide(color: palette.accent),
              minimumSize: const Size(0, 43),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
              shape: actionShape,
              textStyle: actionText,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(label, style: const TextStyle(fontSize: 10)),
                const SizedBox(height: 1),
                Text(time),
              ],
            ),
          ),
        );
      }
      return PaletteAction(
        height: 43,
        radius: 10,
        onPressed: available ? () => openAttendance(checkout) : null,
        child: Text(label, textAlign: TextAlign.center, style: actionText),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(15, 15, 15, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [mobileCardShadow],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.event_available_outlined,
                color: palette.accent,
                size: 29,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      overnightShift == null
                          ? 'Kehadiran hari ini'
                          : 'Shift malam aktif',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${weekdays[shiftDay.weekday - 1]}, ${shiftDay.day} ${months[shiftDay.month - 1]}',
                      style: const TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const Divider(height: 22, color: mobileBorder),
          Row(
            children: [
              const Icon(Icons.schedule_outlined, color: muted, size: 25),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Jadwal kerja',
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                    Text(
                      overnightShift != null
                          ? 'Clock In ${displayClock(checkedInAt)} WIB'
                          : schedule == null
                          ? 'Tidak ada jadwal hari ini'
                          : '${displayClock(schedule['start_time'])}–${displayClock(schedule['end_time'])} WIB',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: clockButton(
                  checkout: false,
                  recordedAt: checkedInAt,
                  available:
                      overnightShift == null &&
                      (schedule != null || checkedInAt != null),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: clockButton(
                  checkout: true,
                  recordedAt: checkedOutAt,
                  available:
                      overnightShift != null ||
                      schedule != null ||
                      checkedOutAt != null,
                ),
              ),
            ],
          ),
          const Divider(height: 15, color: mobileBorder),
          Row(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 22,
                color: Color(0xff18bb51),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Lokasi kantor',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (!hasLocations)
                      const Text(
                        'Belum ada titik absensi yang diizinkan.',
                        style: TextStyle(fontSize: 11, color: muted),
                      )
                    else if (locating)
                      const Text(
                        'Memeriksa posisi…',
                        style: TextStyle(fontSize: 11, color: muted),
                      )
                    else if (gpsError != null)
                      Text(
                        gpsError!,
                        style: const TextStyle(fontSize: 11, color: muted),
                      )
                    else if (radius != null) ...[
                      Text(
                        radius.distance <= radius.radius
                            ? 'Dalam radius'
                            : requiresPreciseWebLocation &&
                                  overlapsAttendanceRadius(
                                    gps!,
                                    radius.distance,
                                    radius.radius,
                                  )
                            ? 'Posisi belum pasti. Periksa ulang.'
                            : 'Di luar radius',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: radius.distance <= radius.radius
                              ? const Color(0xff16763b)
                              : requiresPreciseWebLocation &&
                                    overlapsAttendanceRadius(
                                      gps!,
                                      radius.distance,
                                      radius.radius,
                                    )
                              ? muted
                              : accentRed,
                        ),
                      ),
                      Text(
                        'Jarak ${distanceLabel(radius.distance)} · Radius ${radius.radius.round()} m',
                        style: const TextStyle(fontSize: 11, color: muted),
                      ),
                    ],
                  ],
                ),
              ),
              if (hasLocations)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accent,
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                  ),
                  onPressed: locating ? null : () => locate(),
                  child: Text(
                    radius == null || gpsError != null
                        ? 'Periksa radius'
                        : 'Periksa ulang',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> showAllMenus() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Semua menu',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup menu',
                  onPressed: () => Navigator.pop(sheetContext),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Flexible(
              child: GridView.count(
                crossAxisCount: 4,
                shrinkWrap: true,
                mainAxisSpacing: 16,
                childAspectRatio: 1,
                children: [
                  for (final item in <(String, String, Color, VoidCallback)>[
                    (
                      'business-trip',
                      'Cuti',
                      const Color(0xffc76685),
                      () => request('cuti'),
                    ),
                    (
                      'hospital',
                      'Sakit',
                      const Color(0xff6286c8),
                      () => request('sakit'),
                    ),
                    (
                      'policy',
                      'Izin',
                      const Color(0xffb47d43),
                      () => request('izin'),
                    ),
                    (
                      'overtime',
                      'Lembur',
                      const Color(0xff9273c6),
                      widget.openOvertime,
                    ),
                    (
                      'reimbursement',
                      'Klaim',
                      const Color(0xff4e9273),
                      () => request('klaim'),
                    ),
                    (
                      'calendar',
                      'Kalender',
                      const Color(0xff438e99),
                      widget.openCalendar,
                    ),
                    (
                      'time',
                      'Absensi',
                      const Color(0xff6286c8),
                      () => request('koreksi'),
                    ),
                    (
                      'payslip',
                      'Slip gaji',
                      const Color(0xffb56a9f),
                      () => open('Slip gaji', 'payslips'),
                    ),
                    (
                      'folder-open',
                      'Dokumen',
                      const Color(0xff627bad),
                      () => open('Dokumen', 'documents'),
                    ),
                  ])
                    _tile(item.$1, item.$2, item.$3, () {
                      Navigator.pop(sheetContext);
                      item.$4();
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _tile(String icon, String label, Color color, VoidCallback tap) =>
      InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: tap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon == 'menu')
              SizedBox(
                key: const ValueKey('home-menu-icon'),
                width: 34,
                height: 34,
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < 4; i++)
                      Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(
                          border: Border.all(color: color, width: 2),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
              )
            else
              PixelIcon(icon, size: 34, color: color),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800),
            ),
          ],
        ),
      );

  Future<void> request(String type) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => RequestForm(session: widget.session, type: type),
      ),
    );
    if (mounted) {
      widget.openRequests();
    }
  }
}

class EmployeeAvatar extends StatelessWidget {
  final Session session;
  final String name;
  final double radius;
  const EmployeeAvatar({
    super.key,
    required this.session,
    required this.name,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final path = session.employee['photo_path'];
    final fallback = CircleAvatar(
      radius: radius,
      backgroundColor: palette.blush,
      foregroundColor: palette.accent,
      child: Text(
        accountInitials(name),
        style: TextStyle(fontSize: radius * .7, fontWeight: FontWeight.w800),
      ),
    );
    if (path is! String || path.isEmpty || session.api.token == null) {
      return fallback;
    }
    return ClipOval(
      child: SizedBox.square(
        dimension: radius * 2,
        child: ApiImage(
          api: session.api,
          path: path,
          fallback: fallback,
          avatar: true,
        ),
      ),
    );
  }
}

class ProfileBody extends StatelessWidget {
  final Session session;
  const ProfileBody({super.key, required this.session});

  Future<void> logout(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Keluar dari akun?'),
        content: const Text(
          'Anda perlu masuk kembali untuk menggunakan aplikasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Keluar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await session.logout();
    } catch (error) {
      if (context.mounted) message(context, error);
    }
  }

  Widget profileItem(
    IconData icon,
    String label,
    VoidCallback onTap, {
    required Color iconColor,
    String? subtitle,
    bool nested = false,
  }) => ListTile(
    minTileHeight: 52,
    minLeadingWidth: 24,
    contentPadding: EdgeInsets.only(left: nested ? 34 : 19, right: 18),
    leading: Icon(icon, color: iconColor, size: 22),
    title: Text(
      label,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    ),
    subtitle: subtitle == null
        ? null
        : Text(subtitle, style: const TextStyle(fontSize: 12, color: muted)),
    trailing: const Icon(Icons.chevron_right, color: muted, size: 21),
    onTap: onTap,
  );

  Widget section(
    IconData icon,
    Color iconColor,
    String label,
    List<Widget> children,
  ) => ExpansionTile(
    tilePadding: const EdgeInsets.symmetric(horizontal: 19),
    minTileHeight: 52,
    shape: const Border(),
    collapsedShape: const Border(),
    leading: Icon(icon, color: iconColor, size: 22),
    title: Text(
      label,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    ),
    children: children,
  );

  @override
  Widget build(BuildContext context) {
    final employee = session.employee;
    final name = employee['name']?.toString().trim() ?? '';
    final id = employee['nip']?.toString().trim() ?? '';
    final palette = AppPalette.of(context);
    void open(Widget screen) =>
        Navigator.push(context, MaterialPageRoute(builder: (_) => screen));

    return SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 18),
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.primary,
              gradient: palette.fillGradient,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(19, 12, 19, 21),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  EmployeeAvatar(session: session, name: name, radius: 31),
                  const SizedBox(height: 12),
                  Text(
                    name.isEmpty ? 'Pegawai' : name,
                    style: TextStyle(
                      color: palette.onFill,
                      fontSize: 22,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -.4,
                    ),
                  ),
                  if (employee['position'] != null)
                    Text(
                      employee['position'].toString(),
                      style: TextStyle(color: palette.onFill, fontSize: 13),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          section(
            Icons.person_outline_rounded,
            const Color(0xff2563d9),
            'Data pribadi',
            [
              for (final (label, value) in [
                ('Nama', employee['name']),
                ('Email', employee['email']),
                ('Jabatan', employee['position']),
                ('Unit kerja', employee['work_unit']),
                ('Kantor penempatan', session.profile['office']?['name']),
              ])
                ListTile(
                  dense: true,
                  contentPadding: const EdgeInsets.only(left: 57, right: 19),
                  title: Text(
                    label,
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                  subtitle: Text(
                    value?.toString() ?? '—',
                    style: const TextStyle(color: navy, fontSize: 14),
                  ),
                ),
            ],
          ),
          section(
            Icons.shield_outlined,
            const Color(0xff07976e),
            'Keamanan akun',
            [
              _BiometricPreference(session: session),
              profileItem(
                Icons.phone_android,
                'Perangkat terdaftar',
                () => open(
                  RecordsScreen(
                    session: session,
                    kind: 'devices',
                    title: 'Perangkat terdaftar',
                  ),
                ),
                iconColor: const Color(0xff2563d9),
                nested: true,
              ),
              profileItem(
                Icons.face_retouching_natural,
                'Pengenalan wajah',
                () => open(FaceRegistrationScreen(session: session)),
                subtitle: session.faceReady
                    ? 'Wajah terverifikasi'
                    : session.registrationComplete
                    ? 'Foto terdaftar dari aplikasi'
                    : 'Belum terdaftar',
                iconColor: const Color(0xff0893a8),
                nested: true,
              ),
              profileItem(
                Icons.lock_outline,
                'Ubah kata sandi',
                () => open(PasswordScreen(session: session)),
                subtitle: session.profile['password_managed_by_sso'] == true
                    ? 'Kata sandi akun SSO BKK Jateng'
                    : null,
                iconColor: const Color(0xffbc6507),
                nested: true,
              ),
            ],
          ),
          profileItem(
            Icons.palette_outlined,
            'Tema aplikasi',
            () {
              final controller = AppearanceScope.of(context);
              open(ThemeSettingsScreen(controller: controller));
            },
            subtitle: palette.description,
            iconColor: const Color(0xff8052d3),
          ),
          profileItem(
            Icons.photo_camera_outlined,
            'Ubah foto profil',
            () => open(
              ProfilePhotoScreen(
                session: session,
                currentAvatar: EmployeeAvatar(
                  session: session,
                  name: name,
                  radius: 56,
                ),
              ),
            ),
            iconColor: palette.primary,
          ),
          profileItem(
            Icons.support_agent_outlined,
            'Bantuan',
            () => showSupportContacts(context, session.api),
            iconColor: const Color(0xffbc6507),
          ),
          profileItem(
            Icons.power_settings_new_rounded,
            'Keluar',
            () => logout(context),
            iconColor: const Color(0xffd63d58),
          ),
          const Divider(indent: 19, endIndent: 19),
          ListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 19),
            title: const Text(
              'ID Pegawai',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            subtitle: Text(
              id.isEmpty ? '—' : id,
              style: const TextStyle(color: muted),
            ),
            trailing: id.isEmpty
                ? null
                : TextButton.icon(
                    style: TextButton.styleFrom(backgroundColor: palette.blush),
                    icon: const Icon(Icons.copy_outlined, size: 16),
                    label: const Text('Salin'),
                    onPressed: () async {
                      try {
                        await Clipboard.setData(ClipboardData(text: id));
                        if (context.mounted) {
                          message(context, 'ID pegawai disalin.');
                        }
                      } catch (_) {
                        if (context.mounted) {
                          message(context, 'ID pegawai belum bisa disalin.');
                        }
                      }
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _BiometricPreference extends StatefulWidget {
  final Session session;
  const _BiometricPreference({required this.session});

  @override
  State<_BiometricPreference> createState() => _BiometricPreferenceState();
}

class _BiometricPreferenceState extends State<_BiometricPreference>
    with WidgetsBindingObserver {
  late Future<bool> availability;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    availability = widget.session.biometrics.isAvailable();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !busy) {
      setState(() => availability = widget.session.biometrics.isAvailable());
    }
  }

  Future<void> toggle(bool enabled) async {
    setState(() => busy = true);
    try {
      final updated = await widget.session.setBiometricsEnabled(enabled);
      if (!updated && mounted) {
        message(context, 'Biometrik belum berhasil dikonfirmasi.');
      }
    } catch (_) {
      if (mounted) {
        message(context, 'Pengaturan biometrik belum bisa disimpan.');
      }
    } finally {
      if (mounted) {
        setState(() {
          busy = false;
          availability = widget.session.biometrics.isAvailable();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<bool>(
    future: availability,
    builder: (context, snapshot) {
      final enabled = widget.session.biometricsEnabled;
      final available = snapshot.data == true;
      final checking = snapshot.connectionState == ConnectionState.waiting;
      return SwitchListTile(
        contentPadding: const EdgeInsets.only(left: 34, right: 18),
        secondary: const Icon(Icons.fingerprint, color: Color(0xff8052d3)),
        title: const Text('Buka dengan biometrik'),
        subtitle: Text(
          enabled
              ? 'Diminta saat aplikasi dibuka ulang'
              : checking
              ? 'Memeriksa biometrik perangkat'
              : available
              ? 'Sidik jari, Touch ID, atau Face ID'
              : 'Biometrik belum tersedia atau belum diatur di perangkat',
        ),
        value: enabled,
        onChanged: !busy && (available || enabled) ? toggle : null,
      );
    },
  );
}

class PasswordScreen extends StatefulWidget {
  final Session session;
  const PasswordScreen({super.key, required this.session});
  @override
  State<PasswordScreen> createState() => _PasswordScreenState();
}

class _PasswordScreenState extends State<PasswordScreen> {
  final key = GlobalKey<FormState>();
  final old = TextEditingController(),
      password = TextEditingController(),
      confirm = TextEditingController();
  bool busy = false;
  @override
  void dispose() {
    old.dispose();
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ubah kata sandi')),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(22),
      child: Form(
        key: key,
        child: Column(
          children: [
            Text(
              widget.session.profile['password_managed_by_sso'] == true
                  ? 'Perubahan berlaku untuk akun SSO BKK Jateng. Gunakan minimal 12 karakter. Sesi perangkat lain akan dikeluarkan.'
                  : 'Gunakan setidaknya 12 karakter. Sesi perangkat lain akan dikeluarkan setelah kata sandi berubah.',
              style: TextStyle(color: muted, height: 1.5),
            ),
            const SizedBox(height: 24),
            for (final entry in [
              (old, 'Kata sandi saat ini'),
              (password, 'Kata sandi baru'),
              (confirm, 'Konfirmasi kata sandi'),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: TextFormField(
                  controller: entry.$1,
                  obscureText: true,
                  decoration: InputDecoration(labelText: entry.$2),
                  validator: (v) => v == null || v.isEmpty
                      ? 'Wajib diisi.'
                      : entry.$1 == password && v.length < 12
                      ? 'Minimal 12 karakter.'
                      : entry.$1 == confirm && v != password.text
                      ? 'Konfirmasi tidak sesuai.'
                      : null,
                ),
              ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      if (!key.currentState!.validate()) {
                        return;
                      }
                      setState(() => busy = true);
                      try {
                        await widget.session.api.send(
                          'me/password',
                          method: 'PUT',
                          body: {
                            'current_password': old.text,
                            'password': password.text,
                            'password_confirmation': confirm.text,
                          },
                        );
                        await widget.session.refresh();
                        if (context.mounted) {
                          message(context, 'Kata sandi berhasil diubah.');
                          Navigator.pop(context);
                        }
                      } catch (e) {
                        if (context.mounted) {
                          message(context, e);
                        }
                      } finally {
                        if (mounted) {
                          setState(() => busy = false);
                        }
                      }
                    },
              child: Text(busy ? 'Menyimpan…' : 'Simpan kata sandi'),
            ),
          ],
        ),
      ),
    ),
  );
}
