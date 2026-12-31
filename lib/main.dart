import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/api.dart';
import 'core/android_push.dart';
import 'screens/records.dart';
import 'core/ui.dart';
import 'screens/android_update_gate.dart';
import 'screens/login.dart';
import 'screens/home.dart';
import 'screens/face_registration.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(whiteNavigationOverlay);
  runApp(SEMARApp());
}

class SEMARApp extends StatefulWidget {
  final Session? session;
  const SEMARApp({super.key, this.session});
  @override
  State<SEMARApp> createState() => _SEMARAppState();
}

class _SEMARAppState extends State<SEMARApp> {
  final navigator = GlobalKey<NavigatorState>();
  late final Session session = widget.session ?? Session();
  late final AppearanceController appearance = AppearanceController(
    session.storage,
  );
  late final AndroidPushController push = AndroidPushController(
    session: session,
    openInbox: () {
      navigator.currentState?.push(
        MaterialPageRoute(
          builder: (_) => RecordsScreen(
            session: session,
            kind: 'notifications',
            title: 'Notifikasi',
          ),
        ),
      );
    },
  );
  @override
  void initState() {
    super.initState();
    session.addListener(changed);
    push.start();
    appearance.restore();
    session.boot();
  }

  void changed() {
    if (session.ready &&
        (session.api.token == null ||
            (session.signedIn && session.requiresFaceRegistration))) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          navigator.currentState?.popUntil((route) => route.isFirst);
        }
      });
    }
  }

  @override
  void dispose() {
    push.dispose();
    session.removeListener(changed);
    appearance.dispose();
    if (widget.session == null) {
      session.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<AppPalette>(
    valueListenable: appearance,
    builder: (context, palette, _) => MaterialApp(
      builder: (context, child) => AppearanceScope(
        controller: appearance,
        child: kIsWeb
            ? ColoredBox(
                color: mobileBackground,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: LayoutBuilder(
                      builder: (context, constraints) => MediaQuery(
                        data: MediaQuery.of(
                          context,
                        ).copyWith(size: constraints.biggest),
                        child: child!,
                      ),
                    ),
                  ),
                ),
              )
            : AndroidNavigationBackground(
                child: AndroidUpdateGate(child: child!),
              ),
      ),
      themeAnimationDuration: Duration.zero,
      title: 'SEMAR BKK Jateng',
      navigatorKey: navigator,
      debugShowCheckedModeBanner: false,
      theme: appTheme(palette),
      locale: const Locale('id'),
      supportedLocales: const [Locale('id')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: ListenableBuilder(
        listenable: session,
        builder: (context, _) => !session.ready
            ? const Scaffold(
                backgroundColor: mobileBackground,
                body: Center(child: BouncingDots(dotSize: 10)),
              )
            : session.signedIn
            ? (session.requiresFaceRegistration
                  ? FaceRegistrationScreen(
                      session: session,
                      requiredEnrollment: true,
                    )
                  : HomeScreen(session: session))
            : LoginScreen(session: session),
      ),
    ),
  );
}
