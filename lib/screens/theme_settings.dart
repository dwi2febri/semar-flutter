import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/ui.dart';

class ThemeSettingsScreen extends StatefulWidget {
  final AppearanceController controller;
  const ThemeSettingsScreen({super.key, required this.controller});

  @override
  State<ThemeSettingsScreen> createState() => _ThemeSettingsScreenState();
}

class _ThemeSettingsScreenState extends State<ThemeSettingsScreen> {
  late List<Color> _colors = [...widget.controller.value.colors];
  bool _saving = false;

  void _changeLength(int length) {
    setState(() {
      while (_colors.length > length) {
        _colors.removeLast();
      }
      while (_colors.length < length) {
        _colors.add(
          ThemeSwatch.values
              .firstWhere((swatch) => !_colors.contains(swatch.color))
              .color,
        );
      }
    });
  }

  Future<void> _pickColor(int index) async {
    final label = index == 0 ? 'Warna utama' : 'Warna ${index + 1}';
    final color = await showModalBottomSheet<Color>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _ColorPicker(label: label, initialColor: _colors[index]),
    );
    if (!mounted || color == null) return;
    setState(() => _colors[index] = color);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await widget.controller.save(AppPalette(_colors));
      if (!mounted) return;
      Navigator.pop(context);
      message(context, 'Tema aplikasi disimpan.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      message(context, 'Tema belum tersimpan. Silakan coba lagi.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = AppPalette(_colors);
    return Scaffold(
      appBar: AppBar(title: const Text('Tema aplikasi')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
        children: [
          const Text(
            'Pratinjau tema',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Container(
            height: 76,
            decoration: BoxDecoration(
              color: preview.primary,
              gradient: preview.gradient,
              border: Border.all(color: mobileBorder),
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          const SizedBox(height: 23),
          const Text(
            'Jumlah warna',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          MobileFilters(
            labels: const ['1 warna', '2 warna', '3 warna'],
            selected: _colors.length - 1,
            onChanged: (index) {
              if (!_saving) _changeLength(index + 1);
            },
          ),
          const SizedBox(height: 18),
          for (var index = 0; index < _colors.length; index++) ...[
            Text(
              index == 0 ? 'Warna utama' : 'Warna ${index + 1}',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            ListTile(
              tileColor: mobileBackground,
              shape: RoundedRectangleBorder(
                side: const BorderSide(color: mobileBorder),
                borderRadius: BorderRadius.circular(14),
              ),
              leading: _ColorSample(color: _colors[index]),
              title: Text(colorHex(_colors[index])),
              trailing: const Icon(Icons.colorize_outlined, size: 21),
              onTap: _saving ? null : () => _pickColor(index),
            ),
            const SizedBox(height: 13),
          ],
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _saving
                  ? null
                  : () => setState(
                      () => _colors = [...AppPalette.standard.colors],
                    ),
              child: const Text('Reset ke biru'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(20, 8, 20, 12),
        child: PaletteAction(
          onPressed: _saving ? null : _save,
          child: _saving
              ? const BouncingDots(dotSize: 6)
              : const Text('Simpan tema'),
        ),
      ),
    );
  }
}

class _ColorSample extends StatelessWidget {
  final Color color;

  const _ColorSample({required this.color});

  @override
  Widget build(BuildContext context) => Container(
    width: 34,
    height: 34,
    decoration: BoxDecoration(
      color: color,
      border: Border.all(color: mobileBorder),
      borderRadius: BorderRadius.circular(8),
    ),
  );
}

class _ColorPicker extends StatefulWidget {
  final String label;
  final Color initialColor;

  const _ColorPicker({required this.label, required this.initialColor});

  @override
  State<_ColorPicker> createState() => _ColorPickerState();
}

class _ColorPickerState extends State<_ColorPicker> {
  late HSVColor _selection = HSVColor.fromColor(widget.initialColor);
  late final TextEditingController _hex = TextEditingController(
    text: colorHex(widget.initialColor),
  );
  late final List<TextEditingController> _rgb = [
    for (final shift in [16, 8, 0])
      TextEditingController(
        text: ((widget.initialColor.toARGB32() >> shift) & 255).toString(),
      ),
  ];
  bool _valid = true;

  @override
  void dispose() {
    _hex.dispose();
    for (final field in _rgb) {
      field.dispose();
    }
    super.dispose();
  }

  void _update(HSVColor value, {bool keepHex = false, bool keepRgb = false}) {
    setState(() {
      _selection = value;
      _valid = true;
      final color = value.toColor();
      if (!keepHex) _hex.text = colorHex(color);
      if (!keepRgb) {
        final rgb = color.toARGB32();
        for (var index = 0; index < 3; index++) {
          _rgb[index].text = ((rgb >> (16 - index * 8)) & 255).toString();
        }
      }
    });
  }

  void _changeHex(String value) {
    final color = parseColorHex(value);
    if (color == null) {
      setState(() => _valid = false);
      return;
    }
    _update(HSVColor.fromColor(color), keepHex: true);
  }

  void _changeRgb() {
    final values = _rgb.map((field) => int.tryParse(field.text)).toList();
    if (values.any((value) => value == null || value < 0 || value > 255)) {
      setState(() => _valid = false);
      return;
    }
    _update(
      HSVColor.fromColor(
        Color.fromARGB(255, values[0]!, values[1]!, values[2]!),
      ),
      keepRgb: true,
    );
  }

  Widget _saturationField() => SizedBox(
    height: 152,
    child: LayoutBuilder(
      builder: (context, constraints) {
        void select(Offset position) {
          _update(
            _selection
                .withSaturation(
                  (position.dx / constraints.maxWidth).clamp(0, 1),
                )
                .withValue(
                  (1 - position.dy / constraints.maxHeight).clamp(0, 1),
                ),
          );
        }

        return Semantics(
          label:
              'Saturasi dan kecerahan. Bisa juga diatur melalui HEX atau RGB.',
          child: GestureDetector(
            onTapDown: (event) => select(event.localPosition),
            onPanStart: (event) => select(event.localPosition),
            onPanUpdate: (event) => select(event.localPosition),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    Colors.white,
                    HSVColor.fromAHSV(1, _selection.hue, 1, 1).toColor(),
                  ],
                ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                fit: StackFit.expand,
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                      ),
                      border: Border.all(color: mobileBorder),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  Positioned(
                    left: _selection.saturation * constraints.maxWidth - 9,
                    top: (1 - _selection.value) * constraints.maxHeight - 9,
                    child: IgnorePointer(
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 2),
                          boxShadow: const [
                            BoxShadow(color: Colors.black, blurRadius: 3),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );

  Widget _hueSlider() => Semantics(
    label: 'Spektrum warna',
    child: Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          left: 15,
          right: 15,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  for (var hue = 0.0; hue < 360; hue += 60)
                    HSVColor.fromAHSV(1, hue, 1, 1).toColor(),
                  const Color(0xffff0000),
                ],
              ),
              borderRadius: BorderRadius.circular(8),
            ),
            child: const SizedBox(height: 12),
          ),
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            activeTrackColor: Colors.transparent,
            inactiveTrackColor: Colors.transparent,
            thumbColor: HSVColor.fromAHSV(1, _selection.hue, 1, 1).toColor(),
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 10),
          ),
          child: Slider(
            value: _selection.hue,
            max: 360,
            semanticFormatterCallback: (value) => '${value.round()} derajat',
            onChanged: (value) => _update(_selection.withHue(value)),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Pilih ${widget.label.toLowerCase()}',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 16),
              _saturationField(),
              _hueSlider(),
              Row(
                children: [
                  _ColorSample(color: _selection.toColor()),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _hex,
                      decoration: const InputDecoration(
                        labelText: 'HEX',
                        hintText: '#B9E0FC',
                      ),
                      keyboardType: TextInputType.visiblePassword,
                      textCapitalization: TextCapitalization.characters,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp(r'[#0-9a-fA-F]'),
                        ),
                        LengthLimitingTextInputFormatter(7),
                      ],
                      onChanged: _changeHex,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  for (var index = 0; index < _rgb.length; index++) ...[
                    if (index > 0) const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _rgb[index],
                        decoration: InputDecoration(
                          labelText: ['R', 'G', 'B'][index],
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(3),
                        ],
                        onChanged: (_) => _changeRgb(),
                      ),
                    ),
                  ],
                ],
              ),
              if (!_valid)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'HEX harus berisi 6 digit. Nilai RGB antara 0 dan 255.',
                    style: TextStyle(color: accentRed, fontSize: 12),
                  ),
                ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final preset in ThemeSwatch.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ActionChip(
                          avatar: CircleAvatar(backgroundColor: preset.color),
                          label: Text(preset.label),
                          onPressed: () =>
                              _update(HSVColor.fromColor(preset.color)),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: _valid
                    ? () => Navigator.pop(context, _selection.toColor())
                    : null,
                child: const Text('Pakai warna'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
