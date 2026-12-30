import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'appearance.dart';

export 'appearance.dart';

const teal = Color(0xff087f83);
const navy = Color(0xff101e35);
const accentRed = Color(0xffbc2037);
const actionBlue = Color(0xff1552c8);
const shortcutRed = Color(0xffed174b);
const shortcutBlue = Color(0xff1669ff);
const shortcutAmber = Color(0xffe98700);
const shortcutViolet = Color(0xff8545ff);
const shortcutGreen = Color(0xff12a258);
const shortcutCyan = Color(0xff00a3bb);
const mobileBackground = Color(0xfffafbfd);
const mobileBorder = Color(0xffd5dce7);
const weekdays = [
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  'Jumat',
  'Sabtu',
  'Minggu',
];
const panel = Color(0xfff0f4f5);
const muted = Color(0xff62717d);

ThemeData appTheme([AppPalette palette = AppPalette.standard]) => ThemeData(
  extensions: [palette],
  useMaterial3: true,
  colorScheme: ColorScheme.fromSeed(
    seedColor: palette.primary,
    primary: palette.accent,
    onPrimary: Colors.white,
    surface: Colors.white,
  ),
  scaffoldBackgroundColor: Colors.white,
  textTheme: ThemeData.light().textTheme.apply(
    bodyColor: navy,
    displayColor: navy,
  ),
  appBarTheme: const AppBarTheme(
    backgroundColor: Colors.white,
    foregroundColor: navy,
    centerTitle: false,
    elevation: 0,
    systemOverlayStyle: whiteNavigationOverlay,
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: panel,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
    border: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xffd3dde1)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: const BorderSide(color: Color(0xffd3dde1)),
    ),
    focusedBorder: OutlineInputBorder(
      borderRadius: BorderRadius.circular(14),
      borderSide: BorderSide(color: palette.accent, width: 1.7),
    ),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(double.infinity, 54),
      textStyle: const TextStyle(
        fontSize: 16,
        fontFamily: 'Roboto',
        fontWeight: FontWeight.w700,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    backgroundColor: Colors.white,
    indicatorColor: palette.blush,
  ),
);

class PixelIcon extends StatelessWidget {
  final String name;
  final Color color;
  final double size;

  const PixelIcon(this.name, {super.key, required this.color, this.size = 24});

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    'assets/mekari-pixel/$name.svg',
    width: size,
    height: size,
    colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    excludeFromSemantics: true,
  );
}

class Brand extends StatelessWidget {
  final double width;
  const Brand({super.key, this.width = 166});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final tileSize = width * 96 / 353;
    return Semantics(
      image: true,
      label: 'SEMAR',
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: width,
          height: tileSize,
          child: Row(
            children: [
              SizedBox.square(
                dimension: tileSize,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.primary,
                    gradient: palette.fillGradient,
                    borderRadius: BorderRadius.circular(tileSize * 23 / 96),
                  ),
                  child: SvgPicture.asset(
                    'assets/semar-symbol.svg',
                    colorMapper: _BrandColors(
                      ink: palette.onFill == Colors.black ? navy : Colors.white,
                      accent: Color.lerp(palette.primary, palette.onFill, .65)!,
                    ),
                    excludeFromSemantics: true,
                  ),
                ),
              ),
              SizedBox(width: width * 12 / 353),
              Expanded(
                child: SvgPicture.asset(
                  'assets/semar-wordmark.svg',
                  colorMapper: _BrandColors(
                    ink: Color.lerp(palette.accent, navy, .65)!,
                    accent: palette.accent,
                  ),
                  excludeFromSemantics: true,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BrandColors extends ColorMapper {
  final Color ink;
  final Color accent;

  const _BrandColors({required this.ink, required this.accent});

  @override
  Color substitute(
    String? id,
    String elementName,
    String attributeName,
    Color color,
  ) => color == Colors.white || color == const Color(0xff102431) ? ink : accent;

  @override
  bool operator ==(Object other) =>
      other is _BrandColors && other.ink == ink && other.accent == accent;

  @override
  int get hashCode => Object.hash(ink, accent);
}

const mobileCardShadow = BoxShadow(
  color: Color(0x2024171e),
  blurRadius: 16,
  offset: Offset(0, 5),
);

class MobileCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool raised;
  const MobileCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
    this.raised = false,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: raised ? Colors.white : mobileBackground,
      border: Border.all(color: mobileBorder),
      borderRadius: BorderRadius.circular(16),
      boxShadow: raised ? const [mobileCardShadow] : null,
    ),
    child: child,
  );
}

class MobileFilters extends StatelessWidget {
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onChanged;
  const MobileFilters({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (var index = 0; index < labels.length; index++) ...[
        if (index > 0) const SizedBox(width: 7),
        Expanded(
          child: Semantics(
            selected: selected == index,
            child: OutlinedButton(
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                foregroundColor: selected == index
                    ? AppPalette.of(context).accent
                    : navy,
                backgroundColor: selected == index
                    ? AppPalette.of(context).blush
                    : Colors.white,
                side: BorderSide(
                  color: selected == index
                      ? AppPalette.of(context).blush
                      : mobileBorder,
                ),
                textStyle: TextStyle(
                  fontFamily: 'Roboto',
                  fontSize: 12,
                  fontWeight: selected == index
                      ? FontWeight.w800
                      : FontWeight.w500,
                ),
              ),
              onPressed: () => onChanged(index),
              child: Text(labels[index], textAlign: TextAlign.center),
            ),
          ),
        ),
      ],
    ],
  );
}

String accountInitials(String name) {
  final initials = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty)
      .take(2)
      .map((part) => String.fromCharCode(part.runes.first))
      .join()
      .toUpperCase();
  return initials.isEmpty ? 'P' : initials;
}

String shortDate(DateTime date) =>
    '${date.day} ${months[date.month - 1].substring(0, 3)} ${date.year}';
String displayClock(dynamic value) =>
    value == null ? '--:--' : clock(value).replaceAll(':', '.');

Future<T?> showSearchableChoice<T extends Object>({
  required BuildContext context,
  required String title,
  required String searchHint,
  required List<({T id, String name, String? subtitle})> options,
  required T? selected,
}) {
  var query = '';
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (sheetContext) => Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .60,
          child: StatefulBuilder(
            builder: (context, setSheetState) {
              final palette = AppPalette.of(context);
              final words = query.toLowerCase().trim().split(RegExp(r'\s+'));
              final matches = options.where((option) {
                final text = '${option.name} ${option.subtitle ?? ''}'
                    .toLowerCase();
                return words.every(text.contains);
              }).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ColoredBox(
                    color: Colors.white,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                          child: Text(
                            title,
                            style: const TextStyle(
                              color: navy,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                          child: TextField(
                            decoration: InputDecoration(
                              hintText: searchHint,
                              filled: true,
                              fillColor: const Color(0xfff4f7f8),
                              prefixIcon: const Icon(Icons.search, size: 21),
                            ),
                            textInputAction: TextInputAction.search,
                            onChanged: (value) =>
                                setSheetState(() => query = value),
                          ),
                        ),
                        const Divider(height: 1, color: mobileBorder),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Material(
                      color: Colors.white,
                      clipBehavior: Clip.hardEdge,
                      child: matches.isEmpty
                          ? const Center(
                              child: Text(
                                'Tidak ada hasil pencarian.',
                                style: TextStyle(color: muted),
                              ),
                            )
                          : ListView.builder(
                              keyboardDismissBehavior:
                                  ScrollViewKeyboardDismissBehavior.onDrag,
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              itemCount: matches.length,
                              itemBuilder: (context, index) {
                                final option = matches[index];
                                final active = option.id == selected;
                                return Material(
                                  color: active ? palette.blush : Colors.white,
                                  child: ListTile(
                                    contentPadding: const EdgeInsets.symmetric(
                                      horizontal: 20,
                                    ),
                                    title: Text(option.name),
                                    subtitle: option.subtitle == null
                                        ? null
                                        : Text(option.subtitle!),
                                    selected: active,
                                    selectedColor: palette.accent,
                                    trailing: active
                                        ? const Icon(Icons.check, size: 20)
                                        : null,
                                    onTap: () =>
                                        Navigator.pop(sheetContext, option.id),
                                  ),
                                );
                              },
                            ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}

class Surface extends StatelessWidget {
  final Widget child;
  final Color? color;
  final EdgeInsets padding;
  const Surface({
    super.key,
    required this.child,
    this.color,
    this.padding = const EdgeInsets.all(18),
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: padding,
    decoration: BoxDecoration(
      color: color ?? panel,
      borderRadius: BorderRadius.circular(18),
    ),
    child: child,
  );
}

class Heading extends StatelessWidget {
  final String title;
  final String? subtitle;
  const Heading(this.title, {super.key, this.subtitle});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 22),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -.6,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 8),
          Text(subtitle!, style: const TextStyle(color: muted, height: 1.5)),
        ],
      ],
    ),
  );
}

class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final good = ['approved', 'hadir', 'Aktif'].contains(status);
    final waiting = [
      'submitted',
      'terlambat',
      'izin',
      'cuti',
      'sakit',
    ].contains(status);
    final color = good
        ? const Color(0xff226c35)
        : waiting
        ? const Color(0xff9b6415)
        : status == 'tidak_hadir'
        ? accentRed
        : muted;
    const labels = {
      'approved': 'Disetujui',
      'submitted': 'Menunggu',
      'rejected': 'Ditolak',
      'cancelled': 'Dibatalkan',
      'hadir': 'Hadir',
      'izin': 'Izin',
      'cuti': 'Cuti',
      'sakit': 'Sakit',
      'tidak_hadir': 'Tidak hadir',
      'terlambat': 'Terlambat',
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: good
            ? const Color(0xffd2f3d3)
            : waiting
            ? const Color(0xffffe8b4)
            : color.withValues(alpha: .1),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        labels[status] ?? status,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

void message(BuildContext context, Object text) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(text.toString()),
      behavior: SnackBarBehavior.floating,
    ),
  );
}

String dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
const months = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];
String dateLabel(dynamic value) {
  final d = DateTime.tryParse(value.toString());
  return d == null ? '—' : '${d.day} ${months[d.month - 1]} ${d.year}';
}

String clock(dynamic value) {
  if (value == null) {
    return '--:--';
  }
  final d = DateTime.tryParse(value.toString());
  if (d == null) {
    return value.toString().substring(0, value.toString().length.clamp(0, 5));
  }
  final wib = d.toUtc().add(const Duration(hours: 7));
  return '${wib.hour.toString().padLeft(2, '0')}:${wib.minute.toString().padLeft(2, '0')}';
}

class BouncingDots extends StatefulWidget {
  final double dotSize;
  final Color? color;
  const BouncingDots({super.key, this.dotSize = 8, this.color});

  @override
  State<BouncingDots> createState() => _BouncingDotsState();
}

class _BouncingDotsState extends State<BouncingDots>
    with SingleTickerProviderStateMixin {
  late final AnimationController _cycle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _cycle.stop();
    } else if (!_cycle.isAnimating) {
      _cycle.repeat();
    }
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final jump = widget.dotSize * .8;
    return Semantics(
      label: 'Memuat',
      child: SizedBox(
        height: widget.dotSize + jump * 2,
        child: AnimatedBuilder(
          animation: _cycle,
          builder: (context, _) => Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var index = 0; index < 3; index++) ...[
                if (index > 0) SizedBox(width: widget.dotSize * .65),
                Transform.translate(
                  offset: Offset(0, -jump * _height(index)),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: widget.color ?? AppPalette.of(context).accent,
                      shape: BoxShape.circle,
                    ),
                    child: SizedBox.square(dimension: widget.dotSize),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  double _height(int index) {
    if (_reduceMotion) {
      return 0;
    }
    final phase = (_cycle.value - index * .15) % 1;
    final step = (phase / .36).clamp(0.0, 1.0);
    final arc = math.sin(math.pi * step);
    return arc * arc;
  }
}

class Empty extends StatelessWidget {
  final String text;
  const Empty(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
    child: Center(
      child: Column(
        children: [
          const Icon(Icons.inbox_outlined, size: 42, color: muted),
          const SizedBox(height: 12),
          Text(
            text,
            textAlign: TextAlign.center,
            style: const TextStyle(color: muted, height: 1.5),
          ),
        ],
      ),
    ),
  );
}

String rupiah(dynamic value) {
  final digits = (double.tryParse(value.toString()) ?? 0).round().toString();
  final formatted = digits.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]}.',
  );
  return 'Rp$formatted';
}

Future<TimeOfDay?> showWheelTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
}) {
  var selected = initialTime;
  return showModalBottomSheet<TimeOfDay>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Pilih waktu',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(sheetContext, selected),
                  child: const Text('Simpan'),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          SizedBox(
            height: MediaQuery.sizeOf(sheetContext).height < 550 ? 180 : 250,
            child: CupertinoTheme(
              data: const CupertinoThemeData(
                brightness: Brightness.light,
                textTheme: CupertinoTextThemeData(
                  dateTimePickerTextStyle: TextStyle(color: navy, fontSize: 24),
                ),
              ),
              child: CupertinoDatePicker(
                mode: CupertinoDatePickerMode.time,
                use24hFormat: true,
                backgroundColor: Colors.white,
                initialDateTime: DateTime(
                  2000,
                  1,
                  1,
                  initialTime.hour,
                  initialTime.minute,
                ),
                onDateTimeChanged: (date) =>
                    selected = TimeOfDay(hour: date.hour, minute: date.minute),
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Text(
              'Waktu Indonesia Barat (WIB)',
              style: TextStyle(color: muted, fontSize: 12),
            ),
          ),
        ],
      ),
    ),
  );
}
