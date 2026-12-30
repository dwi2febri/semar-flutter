import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

const accountRed = Color(0xffbb0042);
const whiteNavigationOverlay = SystemUiOverlayStyle(
  statusBarColor: Colors.transparent,
  statusBarIconBrightness: Brightness.dark,
  statusBarBrightness: Brightness.light,
  systemNavigationBarColor: Colors.white,
  systemNavigationBarDividerColor: Colors.white,
  systemNavigationBarIconBrightness: Brightness.dark,
  systemNavigationBarContrastEnforced: false,
);

enum ThemeSwatch {
  red('Merah', accountRed),
  raspberry('Raspberry', Color(0xffa71b60)),
  wine('Marun', Color(0xff841d3c)),
  sunset('Jingga tua', Color(0xffa84212)),
  ochre('Okre', Color(0xff875320)),
  green('Hijau', Color(0xff1f6a48)),
  teal('Toska', Color(0xff006b6f)),
  cobalt('Biru', Color(0xff244da3)),
  navy('Biru tua', Color(0xff293e64)),
  violet('Ungu', Color(0xff6338a2)),
  graphite('Grafit', Color(0xff424956));

  final String label;
  final Color color;
  const ThemeSwatch(this.label, this.color);
}

String colorHex(Color color) =>
    '#${(color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

Color? parseColorHex(String text) {
  final rgb = text.trim().replaceFirst(RegExp(r'^#'), '');
  if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(rgb)) return null;
  return Color(0xff000000 | int.parse(rgb, radix: 16));
}

@immutable
class AppPalette extends ThemeExtension<AppPalette> {
  static const standard = AppPalette._([Color(0xff244da3)]);
  static const _inkLimit = (1.05 / 4.5) - .05;
  final List<Color> colors;
  const AppPalette._(this.colors);

  factory AppPalette(List<Color> colors) {
    if (colors.isEmpty || colors.length > 3) return standard;
    return AppPalette._(List.unmodifiable(colors));
  }

  factory AppPalette.decode(String? value) {
    if (value == null) return standard;
    final presets = ThemeSwatch.values.asNameMap();
    final colors = value
        .split(',')
        .map((code) => parseColorHex(code) ?? presets[code]?.color)
        .toList();
    if (colors.any((color) => color == null)) return standard;
    return AppPalette(colors.cast<Color>());
  }

  String encode() => colors.map(colorHex).join(',');
  String get description => colors
      .map((color) {
        for (final preset in ThemeSwatch.values) {
          if (preset.color == color) return preset.label;
        }
        return colorHex(color);
      })
      .join(' + ');

  Color get primary => colors.first;
  Color get accent => _darkenForWhite(primary);
  Color get onPrimary =>
      primary.computeLuminance() > _inkLimit ? Colors.black : Colors.white;
  Color get onFill =>
      colors.every((color) => color.computeLuminance() > _inkLimit)
      ? Colors.black
      : Colors.white;
  Color get blush =>
      Color.alphaBlend(primary.withValues(alpha: .09), Colors.white);
  LinearGradient? get gradient =>
      colors.length < 2 ? null : LinearGradient(colors: colors);
  LinearGradient? get fillGradient => colors.length < 2
      ? null
      : onFill == Colors.black
      ? gradient
      : LinearGradient(colors: colors.map(_darkenForWhite).toList());

  SystemUiOverlayStyle get headerOverlay => whiteNavigationOverlay.copyWith(
    statusBarIconBrightness: onFill == Colors.white
        ? Brightness.light
        : Brightness.dark,
    statusBarBrightness: onFill == Colors.white
        ? Brightness.dark
        : Brightness.light,
  );

  static Color _darkenForWhite(Color color) {
    if (color.computeLuminance() <= _inkLimit) return color;
    var lower = 0.0;
    var upper = 1.0;
    for (var step = 0; step < 8; step++) {
      final amount = (lower + upper) / 2;
      if (Color.lerp(color, Colors.black, amount)!.computeLuminance() >
          _inkLimit) {
        lower = amount;
      } else {
        upper = amount;
      }
    }
    return Color.lerp(color, Colors.black, upper)!;
  }

  static AppPalette of(BuildContext context) =>
      Theme.of(context).extension<AppPalette>() ?? standard;

  @override
  AppPalette copyWith({List<Color>? colors}) =>
      colors == null ? this : AppPalette(colors);

  @override
  AppPalette lerp(covariant AppPalette? other, double t) =>
      t < .5 ? this : other ?? this;
}

class PaletteHeaderBackground extends StatelessWidget {
  const PaletteHeaderBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.primary,
          gradient: palette.fillGradient,
        ),
      ),
    );
  }
}

class AppearanceController extends ValueNotifier<AppPalette> {
  static const _key = 'app_palette';
  final FlutterSecureStorage _storage;
  bool _saved = false;
  bool _disposed = false;
  AppearanceController(this._storage) : super(AppPalette.standard);

  Future<void> restore() async {
    try {
      final palette = AppPalette.decode(await _storage.read(key: _key));
      if (!_saved && !_disposed) {
        value = palette;
        await _updateLauncherIcon(palette);
      }
    } on Exception {
      // The default works when platform storage is unavailable.
    }
  }

  Future<void> save(AppPalette palette) async {
    await _storage.write(key: _key, value: palette.encode());
    _saved = true;
    if (!_disposed) {
      value = palette;
      await _updateLauncherIcon(palette);
    }
  }

  static const _launcherIcon = MethodChannel(
    'com.bkkjateng.siabsen/launcher-icon',
  );

  Future<void> _updateLauncherIcon(AppPalette palette) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;

    double distance(ThemeSwatch swatch) {
      final color = swatch.color;
      final red = palette.primary.r - color.r;
      final green = palette.primary.g - color.g;
      final blue = palette.primary.b - color.b;
      return 2 * red * red + 4 * green * green + 3 * blue * blue;
    }

    final closest = ThemeSwatch.values.reduce(
      (best, candidate) =>
          distance(candidate) < distance(best) ? candidate : best,
    );
    try {
      await _launcherIcon.invokeMethod<void>('setIcon', closest.name);
    } on PlatformException catch (error) {
      debugPrint('Ikon Android: ${error.code}');
    } on MissingPluginException {
      // The launcher icon channel is available in Android builds.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class AppearanceScope extends InheritedWidget {
  final AppearanceController controller;
  const AppearanceScope({
    super.key,
    required this.controller,
    required super.child,
  });

  static AppearanceController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppearanceScope>()!.controller;

  @override
  bool updateShouldNotify(AppearanceScope oldWidget) =>
      controller != oldWidget.controller;
}

class AndroidNavigationBackground extends StatelessWidget {
  final Widget child;
  const AndroidNavigationBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (kIsWeb || Theme.of(context).platform != TargetPlatform.android) {
      return child;
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: whiteNavigationOverlay,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (!keyboard && padding.bottom > 0)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: padding.bottom,
              child: const IgnorePointer(
                child: AnnotatedRegion<SystemUiOverlayStyle>(
                  value: whiteNavigationOverlay,
                  child: ColoredBox(color: Colors.white),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class PaletteAction extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final double height;
  final double radius;
  const PaletteAction({
    super.key,
    required this.onPressed,
    required this.child,
    this.height = 54,
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final palette = AppPalette.of(context);
    final gradient = onPressed == null ? null : palette.fillGradient;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: gradient,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: gradient == null
              ? palette.primary
              : Colors.transparent,
          foregroundColor: palette.onFill,
          minimumSize: Size(double.infinity, height),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
        onPressed: onPressed,
        child: child,
      ),
    );
  }
}
