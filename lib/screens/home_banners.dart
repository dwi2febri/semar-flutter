import 'dart:async';
import 'package:flutter/material.dart';
import '../core/api.dart';

class HomeBannerSlider extends StatefulWidget {
  final Session session;
  final int refreshVersion;
  const HomeBannerSlider({
    super.key,
    required this.session,
    this.refreshVersion = 0,
  });

  @override
  State<HomeBannerSlider> createState() => _HomeBannerSliderState();
}

class _HomeBannerSliderState extends State<HomeBannerSlider> {
  final _pages = PageController();
  Timer? _timer;
  List<Json> _items = [];
  int _index = 0;
  int _request = 0;
  bool _interacting = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  void _restartTimer() {
    _timer?.cancel();
    if (_items.length < 2) return;
    _timer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted ||
          _interacting ||
          _items.length < 2 ||
          !_pages.hasClients ||
          !TickerMode.of(context))
        return;
      final media = MediaQuery.of(context);
      if (media.disableAnimations ||
          media.accessibleNavigation ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed)
        return;
      unawaited(
        _pages.animateToPage(
          (_index + 1) % _items.length,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeInOut,
        ),
      );
    });
  }

  @override
  void didUpdateWidget(covariant HomeBannerSlider oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion ||
        oldWidget.session != widget.session)
      unawaited(_load());
  }

  Future<void> _load() async {
    final request = ++_request;
    try {
      final response = await widget.session.api
          .send('home/banners')
          .timeout(const Duration(seconds: 6));
      final data = response['data'];
      final items =
          data is Map && data['enabled'] == true && data['items'] is List
          ? (data['items'] as List)
                .whereType<Map>()
                .where(
                  (item) =>
                      item['active'] == true && item['image_url'] is String,
                )
                .map((item) => Map<String, dynamic>.from(item))
                .where((item) {
                  final uri = Uri.tryParse(item['image_url'] as String);
                  return uri != null && ['http', 'https'].contains(uri.scheme);
                })
                .toList()
          : <Json>[];
      if (!mounted || request != _request) return;
      setState(() {
        _items = items;
        _index = 0;
      });
      _restartTimer();
      if (_pages.hasClients) _pages.jumpToPage(0);
    } catch (_) {
      if (!mounted || request != _request) return;
      _timer?.cancel();
      setState(() {
        _items = [];
        _index = 0;
      });
    }
  }

  @override
  void dispose() {
    _request++;
    _timer?.cancel();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 18),
      child: Column(
        children: [
          MouseRegion(
            onEnter: (_) => _interacting = true,
            onExit: (_) => _interacting = false,
            child: Listener(
              onPointerDown: (_) => _interacting = true,
              onPointerUp: (_) => _interacting = false,
              onPointerCancel: (_) => _interacting = false,
              child: AspectRatio(
                aspectRatio: 3,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: PageView.builder(
                    controller: _pages,
                    itemCount: _items.length,
                    onPageChanged: (value) => setState(() => _index = value),
                    itemBuilder: (context, index) => Semantics(
                      label:
                          'Banner ${index + 1} dari ${_items.length}: ${_items[index]['title']}',
                      image: true,
                      child: Image.network(
                        _items[index]['image_url'] as String,
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                        errorBuilder: (_, _, _) => const ColoredBox(
                          color: Color(0xffedf2f7),
                          child: Center(
                            child: Icon(
                              Icons.image_not_supported_outlined,
                              color: Colors.blueGrey,
                            ),
                          ),
                        ),
                        loadingBuilder: (_, child, progress) => progress == null
                            ? child
                            : const ColoredBox(color: Color(0xffedf2f7)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_items.length > 1)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  _items.length,
                  (index) => Semantics(
                    selected: index == _index,
                    button: true,
                    label: 'Tampilkan banner ${index + 1}',
                    child: GestureDetector(
                      onTap: () => _pages.animateToPage(
                        index,
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeInOut,
                      ),
                      child: SizedBox(
                        width: 30,
                        height: 30,
                        child: Center(
                          child: Container(
                            width: index == _index ? 16 : 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: index == _index
                                  ? Theme.of(context).colorScheme.primary
                                  : const Color(0xffcbd5e1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
