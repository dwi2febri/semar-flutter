import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/api_image.dart';
import '../core/ui.dart';

class EmployeeDirectory extends StatefulWidget {
  final Session session;
  final bool active;
  const EmployeeDirectory({
    super.key,
    required this.session,
    required this.active,
  });

  @override
  State<EmployeeDirectory> createState() => _EmployeeDirectoryState();
}

class _EmployeeDirectoryState extends State<EmployeeDirectory> {
  final rows = <Json>[];
  Timer? searchTimer;
  Future<Json>? filterOptions;
  Future<Json>? absences;
  String search = '', branch = '', office = '', workUnit = '', position = '';
  int generation = 0, page = 1;
  bool started = false, loading = false, hasMore = true;
  String? error;

  @override
  void initState() {
    super.initState();
    if (widget.active) openDirectory();
  }

  @override
  void didUpdateWidget(covariant EmployeeDirectory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) openDirectory();
  }

  @override
  void dispose() {
    searchTimer?.cancel();
    super.dispose();
  }

  Future<Json> fetchAbsences() => widget.session.api.send(
    'directory/absent-today',
    timeout: const Duration(seconds: 12),
  );

  void openDirectory() {
    absences = fetchAbsences();
    if (!started) load();
  }

  Future<void> refreshDirectory() async {
    setState(() => absences = fetchAbsences());
    try {
      await Future.wait([load(restart: true), absences!]);
    } catch (_) {
      // The absence panel shows its own retry action.
    }
  }

  Future<void> openAbsence(Json employee) async {
    final absence = employee['absence'] as Map?;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheetContext) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Heading('Tidak hadir hari ini'),
            Text(
              employee['name']?.toString() ?? '',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(absence?['type'] == 'sakit' ? 'Sakit' : 'Cuti'),
              subtitle: Text(
                absence?['label']?.toString() ?? 'Keterangan belum tersedia',
              ),
            ),
            if (absence?['start_date'] != null)
              Text("${absence!['start_date']} - ${absence['end_date']}"),
            const SizedBox(height: 16),
            PaletteAction(
              onPressed: () {
                Navigator.pop(sheetContext);
                openEmployee(employee);
              },
              child: const Text('Lihat profil'),
            ),
          ],
        ),
      ),
    );
  }

  void openEmployee(Json employee) {
    final id = employee['id'];
    if (id is! int) return;
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            _EmployeeDetails(session: widget.session, employee: employee),
      ),
    );
  }

  Future<void> load({bool restart = false}) async {
    if (!restart && (loading || !hasMore)) return;
    final request = ++generation;
    setState(() {
      if (restart) {
        rows.clear();
        page = 1;
        hasMore = true;
      }
      started = true;
      loading = true;
      error = null;
    });
    final params = Uri(
      queryParameters: {
        'page': '$page',
        if (search.isNotEmpty) 'q': search,
        if (branch.isNotEmpty) 'branch_id': branch,
        if (office.isNotEmpty) 'office_id': office,
        if (workUnit.isNotEmpty) 'work_unit': workUnit,
        if (position.isNotEmpty) 'position': position,
      },
    );
    try {
      final response = await widget.session.api.send(
        'directory/employees?${params.query}',
        timeout: const Duration(seconds: 12),
      );
      if (!mounted || request != generation) return;
      setState(() {
        rows.addAll((response['data'] as List? ?? const []).whereType<Json>());
        hasMore = response['next_page_url'] != null;
        page++;
      });
    } catch (failure) {
      if (mounted && request == generation) {
        setState(() => error = failure.toString());
      }
    } finally {
      if (mounted && request == generation) setState(() => loading = false);
    }
  }

  Future<void> chooseFilters() async {
    var selectedBranch = branch;
    var selectedWorkplace = office.isNotEmpty
        ? 'office:$office'
        : workUnit.isNotEmpty
        ? 'unit:$workUnit'
        : '';
    var selectedPosition = position;
    filterOptions ??= widget.session.api.send('directory/filters');
    final value =
        await showModalBottomSheet<
          ({String branch, String workplace, String position})
        >(
          context: context,
          showDragHandle: true,
          useSafeArea: true,
          isScrollControlled: true,
          builder: (context) => StatefulBuilder(
            builder: (context, update) => SafeArea(
              top: false,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
                children: [
                  const Heading('Filter karyawan'),
                  FutureBuilder<Json>(
                    future: filterOptions,
                    builder: (context, snapshot) {
                      if (snapshot.hasError) {
                        return TextButton(
                          onPressed: () => update(
                            () => filterOptions = widget.session.api.send(
                              'directory/filters',
                            ),
                          ),
                          child: const Text(
                            'Pilihan belum dapat dimuat. Coba lagi',
                          ),
                        );
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: BouncingDots());
                      }
                      final officeRows =
                          (snapshot.data!['offices'] as List? ?? const [])
                              .whereType<Json>()
                              .toList();
                      final branches = [
                        (
                          id: '',
                          name: 'Semua cabang',
                          subtitle: null as String?,
                        ),
                        for (final row
                            in (snapshot.data!['branches'] as List? ?? const [])
                                .whereType<Json>())
                          (
                            id: '${row['id']}',
                            name:
                                RegExp(
                                  r'^00000[0-4]$',
                                ).hasMatch('${row['code']}')
                                ? '${row['name']}'
                                : '${row['code']} \u00b7 ${row['name']}',
                            subtitle: null as String?,
                          ),
                      ];
                      final officeType = officeRows
                          .where((row) => '-${row['id']}' == selectedBranch)
                          .firstOrNull?['type'];
                      final units = [
                        for (final unit
                            in (snapshot.data!['work_units'] as List? ??
                                    const [])
                                .whereType<String>())
                          if (selectedBranch.isEmpty ||
                              (officeType == 'KP' &&
                                  !RegExp(
                                    r'\b(?:kantor\s+(?:wilayah|cabang|kas)|kankas)\b',
                                    caseSensitive: false,
                                  ).hasMatch(unit)))
                            (
                              id: 'unit:$unit',
                              name: unit,
                              subtitle: null as String?,
                            ),
                      ];
                      final workplaces = [
                        ...units,
                        if (officeType != 'KP' && officeType != 'KW')
                          for (final row in officeRows)
                            if (row['type'] == 'KK' &&
                                row['active'] != false &&
                                !RegExp(
                                  r'\(\s*(off|nonaktif)\s*\)',
                                  caseSensitive: false,
                                ).hasMatch('${row['name']}') &&
                                (selectedBranch.isEmpty ||
                                    '${row['branch_id']}' == selectedBranch))
                              (
                                id: 'office:${row['id']}',
                                name: '${row['code']} \u00b7 ${row['name']}',
                                subtitle: null as String?,
                              ),
                      ];
                      final workplaceOptions = [
                        (
                          id: '',
                          name: workplaces.isEmpty
                              ? 'Tidak ada pilihan'
                              : 'Semua unit / kantor kas',
                          subtitle: null as String?,
                        ),
                        ...workplaces,
                      ];
                      final positions = [
                        (
                          id: '',
                          name: 'Semua jabatan',
                          subtitle: null as String?,
                        ),
                        for (final role
                            in (snapshot.data!['positions'] as List? ??
                                    const [])
                                .whereType<String>())
                          (id: role, name: role, subtitle: null as String?),
                      ];
                      return Column(
                        children: [
                          filterField(
                            label: 'Kode / cabang',
                            value:
                                (branches
                                            .where(
                                              (item) =>
                                                  item.id == selectedBranch,
                                            )
                                            .firstOrNull ??
                                        branches.first)
                                    .name,
                            onTap: () async {
                              final value = await showSearchableChoice<String>(
                                context: context,
                                title: 'Pilih cabang',
                                searchHint: 'Cari kode atau cabang',
                                options: branches,
                                selected: selectedBranch,
                              );
                              if (context.mounted && value != null) {
                                update(() {
                                  selectedBranch = value;
                                  selectedWorkplace = '';
                                });
                              }
                            },
                          ),
                          const SizedBox(height: 12),
                          filterField(
                            label: 'Unit kerja / kantor kas',
                            value:
                                (workplaceOptions
                                            .where(
                                              (item) =>
                                                  item.id == selectedWorkplace,
                                            )
                                            .firstOrNull ??
                                        workplaceOptions.first)
                                    .name,
                            onTap: workplaces.isEmpty
                                ? null
                                : () async {
                                    final value =
                                        await showSearchableChoice<String>(
                                          context: context,
                                          title:
                                              'Pilih unit kerja / kantor kas',
                                          searchHint:
                                              'Cari unit kerja atau kantor kas',
                                          options: workplaceOptions,
                                          selected: selectedWorkplace,
                                        );
                                    if (context.mounted && value != null) {
                                      update(() => selectedWorkplace = value);
                                    }
                                  },
                          ),
                          const SizedBox(height: 12),
                          filterField(
                            label: 'Jabatan',
                            value:
                                (positions
                                            .where(
                                              (item) =>
                                                  item.id == selectedPosition,
                                            )
                                            .firstOrNull ??
                                        positions.first)
                                    .name,
                            onTap: () async {
                              final value = await showSearchableChoice<String>(
                                context: context,
                                title: 'Pilih jabatan',
                                searchHint: 'Cari jabatan',
                                options: positions,
                                selected: selectedPosition,
                              );
                              if (context.mounted && value != null) {
                                update(() => selectedPosition = value);
                              }
                            },
                          ),
                          const SizedBox(height: 18),
                          PaletteAction(
                            onPressed: () => Navigator.pop(context, (
                              branch: selectedBranch,
                              workplace: selectedWorkplace,
                              position: selectedPosition,
                            )),
                            child: const Text('Terapkan'),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        );
    if (mounted && value != null) {
      searchTimer?.cancel();
      branch = value.branch;
      office = value.workplace.startsWith('office:')
          ? value.workplace.substring(7)
          : '';
      workUnit = value.workplace.startsWith('unit:')
          ? value.workplace.substring(5)
          : '';
      position = value.position;
      await load(restart: true);
    }
  }

  Widget filterField({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) => OutlinedButton(
    onPressed: onTap,
    style: OutlinedButton.styleFrom(
      backgroundColor: Colors.white,
      disabledBackgroundColor: const Color(0xFFF3F5F8),
      foregroundColor: navy,
      side: const BorderSide(color: mobileBorder),
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(color: muted, fontSize: 11)),
              Text(value, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        const Icon(Icons.expand_more, size: 18),
      ],
    ),
  );

  Widget absencePanel() => FutureBuilder<Json>(
    future: absences,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const SizedBox.shrink();
      }
      final people = (snapshot.data?['data'] as List? ?? const [])
          .whereType<Json>()
          .toList();
      final waiting = snapshot.connectionState != ConnectionState.done;
      return Card(
        margin: const EdgeInsets.only(top: 6, bottom: 10),
        color: AppPalette.of(context).blush,
        elevation: 0,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Tidak hadir hari ini',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (!waiting && !snapshot.hasError)
                    Text(
                      '${people.length}',
                      style: TextStyle(
                        color: AppPalette.of(context).accent,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                ],
              ),
              if (snapshot.hasError)
                TextButton(
                  onPressed: () => setState(() => absences = fetchAbsences()),
                  child: const Text('Coba muat ulang'),
                )
              else if (people.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Text(
                    'Tidak ada pegawai cuti atau sakit hari ini.',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                )
              else
                SizedBox(
                  height: 62 + MediaQuery.textScalerOf(context).scale(32),
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    itemCount: people.length,
                    itemBuilder: (context, index) {
                      final employee = people[index];
                      final name = employee['name']?.toString() ?? '';
                      return SizedBox(
                        width: 85,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => openAbsence(employee),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _DirectoryAvatar(
                                  session: widget.session,
                                  name: name,
                                  path: employee['photo_path'] as String?,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  name,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final filtered = office.isNotEmpty || position.isNotEmpty;
    return Column(
      children: [
        ColoredBox(
          color: panel,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(15, 4, 15, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      hintText: 'Cari nama atau NIP',
                      prefixIcon: Icon(Icons.search),
                      fillColor: Colors.white,
                      filled: true,
                    ),
                    onChanged: (value) {
                      search = value.trim();
                      searchTimer?.cancel();
                      searchTimer = Timer(
                        const Duration(milliseconds: 280),
                        () => load(restart: true),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Filter cabang, unit kerja dan jabatan',
                  isSelected: filtered,
                  onPressed: chooseFilters,
                  icon: const Icon(Icons.filter_alt_outlined),
                  selectedIcon: const Icon(Icons.filter_alt),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: refreshDirectory,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(
                16,
                7,
                16,
                7 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: rows.length + 2,
              separatorBuilder: (_, index) => index == 0
                  ? const SizedBox.shrink()
                  : const Divider(height: 1, color: mobileBorder),
              itemBuilder: (context, index) {
                if (index == 0) return absencePanel();
                if (index == rows.length + 1) {
                  if (loading) {
                    return const Padding(
                      padding: EdgeInsets.all(18),
                      child: Center(child: BouncingDots()),
                    );
                  }
                  if (error != null) {
                    return Column(
                      children: [
                        Empty(error!),
                        TextButton(
                          onPressed: load,
                          child: const Text('Coba lagi'),
                        ),
                      ],
                    );
                  }
                  if (rows.isEmpty) {
                    return const Empty('Karyawan tidak ditemukan.');
                  }
                  return hasMore
                      ? TextButton(
                          onPressed: load,
                          child: const Text('Muat lebih banyak'),
                        )
                      : const SizedBox.shrink();
                }
                final employee = rows[index - 1];
                final name = employee['name']?.toString() ?? '';
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 3,
                    vertical: 5,
                  ),
                  leading: _DirectoryAvatar(
                    session: widget.session,
                    name: name,
                    path: employee['photo_path'] as String?,
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, size: 20),
                  onTap: () => openEmployee(employee),
                  title: Text(
                    name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        [
                          if (employee['position'] case final String role) role,
                        ].join(' · '),
                      ),
                      if (employee['office_name'] case final String name)
                        Text(
                          name,
                          style: const TextStyle(color: muted, fontSize: 12),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

class _DirectoryAvatar extends StatelessWidget {
  const _DirectoryAvatar({
    required this.session,
    required this.name,
    this.path,
    this.size = 43,
  });

  final Session session;
  final String name;
  final String? path;
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: Text(
        accountInitials(name),
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    );
    return ClipOval(
      child: ColoredBox(
        color: AppPalette.of(context).blush,
        child: SizedBox.square(
          dimension: size,
          child: path == null
              ? fallback
              : ApiImage(api: session.api, path: path!, fallback: fallback),
        ),
      ),
    );
  }
}

class _EmployeeDetails extends StatefulWidget {
  const _EmployeeDetails({required this.session, required this.employee});

  final Session session;
  final Json employee;

  @override
  State<_EmployeeDetails> createState() => _EmployeeDetailsState();
}

class _EmployeeDetailsState extends State<_EmployeeDetails> {
  late Future<Json> details = load();

  Future<Json> load() => widget.session.api.send(
    'directory/employees/${widget.employee['id']}',
    timeout: const Duration(seconds: 12),
  );

  static const _mailGlyph =
      'M3 5h18a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H3a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1zm0 1 9 7 9-7';
  Widget contactIcon(String path) => SvgPicture.string(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><path d="$path" fill="none" stroke="black" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>',
    width: 23,
    height: 23,
    colorFilter: ColorFilter.mode(
      AppPalette.of(context).accent,
      BlendMode.srcIn,
    ),
    excludeFromSemantics: true,
  );

  Future<void> openContact(Uri uri) async {
    try {
      if (await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
        webOnlyWindowName: '_blank',
      )) {
        return;
      }
    } catch (_) {
      // The contact remains selectable when the device has no handler.
    }
    if (mounted) message(context, 'Aplikasi kontak tidak bisa dibuka.');
  }

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return Scaffold(
      backgroundColor: mobileBackground,
      appBar: AppBar(title: const Text('Detail pegawai')),
      body: SafeArea(
        top: false,
        child: FutureBuilder<Json>(
          future: details,
          builder: (context, snapshot) {
            final data = snapshot.data?['data'];
            final employee = data is Json ? data : widget.employee;
            final name = employee['name']?.toString() ?? '';
            final role = employee['position']?.toString().trim() ?? '';
            final email = employee['email']?.toString().trim() ?? '';
            final fields = [
              ('NIP', employee['nip']),
              ('Jabatan', employee['position']),
              ('Kantor', employee['office_name']),
              ('Unit kerja', employee['work_unit']),
              ('Level', employee['job_level']),
              ('Email', employee['email']),
            ];

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.blush,
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      children: [
                        _DirectoryAvatar(
                          session: widget.session,
                          name: name,
                          size: 76,
                          path: employee['photo_path'] as String?,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          name,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        if (role.isNotEmpty)
                          Text(
                            role,
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: muted),
                          ),
                        if (email.contains('@')) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 7,
                            children: [
                              if (email.contains('@'))
                                IconButton.filledTonal(
                                  tooltip: 'Email',
                                  icon: contactIcon(_mailGlyph),
                                  onPressed: () => openContact(
                                    Uri(scheme: 'mailto', path: email),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (snapshot.connectionState != ConnectionState.done)
                  const Center(child: BouncingDots()),
                if (snapshot.hasError)
                  TextButton(
                    onPressed: () => setState(() => details = load()),
                    child: const Text('Detail belum lengkap. Coba lagi'),
                  ),
                for (final (label, value) in fields)
                  if (value != null && value.toString().trim().isNotEmpty)
                    ListTile(
                      title: Text(
                        label,
                        style: const TextStyle(color: muted, fontSize: 12),
                      ),
                      subtitle: SelectableText(
                        value.toString().trim(),
                        style: const TextStyle(color: navy, fontSize: 15),
                      ),
                      shape: const Border(
                        bottom: BorderSide(color: mobileBorder),
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}
