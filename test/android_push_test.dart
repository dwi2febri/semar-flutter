import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/android_push.dart';

class PushTestSession extends Session {
  bool authenticated = false;
  @override
  bool get signedIn => authenticated && api.token != null;
  @override
  bool get requiresFaceRegistration => false;
  void signIn() {
    authenticated = true;
    api.token = 'session-test';
    device = 'android-test';
    ready = true;
    notifyListeners();
  }

  void signOut() {
    authenticated = false;
    api.token = null;
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = AndroidPushController.channel;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'Android registers case-sensitive FCM token and unlinks session on logout',
    (tester) async {
      final session = PushTestSession()..signIn();
      final requests = <http.Request>[];
      final native = <MethodCall>[];
      var fcmToken = 'FCM_Test:ABC_123456789012345678901234567890';
      messenger.setMockMethodCallHandler(channel, (call) async {
        native.add(call);
        return switch (call.method) {
          'requestPermission' => true,
          'getToken' => fcmToken,
          _ => null,
        };
      });
      final controller = AndroidPushController(
        session: session,
        openInbox: () {},
        createApi: (base, access) => Api(
          base: base,
          client: MockClient((request) async {
            requests.add(request);
            return http.Response(
              request.method == 'DELETE' ? '' : '{"data":{"registered":true}}',
              request.method == 'DELETE' ? 204 : 200,
            );
          }),
        )..token = access,
      );
      controller.start();
      await tester.pump();
      expect(requests.length, 1);
      expect(jsonDecode(requests.single.body), {
        'provider': 'fcm',
        'device_id': 'android-test',
        'token': 'FCM_Test:ABC_123456789012345678901234567890',
      });
      expect(requests.single.headers['Authorization'], 'Bearer session-test');
      expect(
        native.any(
          (call) => call.method == 'setSignedIn' && call.arguments == true,
        ),
        isTrue,
      );
      fcmToken = 'FCM_Rotated:ABC_123456789012345678901234567890';
      controller.sync();
      await tester.pump();
      expect(requests.length, 2);
      expect(jsonDecode(requests.last.body)['token'], fcmToken);
      session.signOut();
      await tester.pump();
      expect(requests.last.method, 'DELETE');
      expect(requests.last.headers['Authorization'], 'Bearer session-test');
      expect(
        native.lastWhere((call) => call.method == 'setSignedIn').arguments,
        false,
      );
      controller.dispose();
      session.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'notification tap is retained while login loads and opens authenticated inbox',
    (tester) async {
      final session = PushTestSession();
      var opens = 0;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'takeInitialNotification' ? '17' : null,
      );
      final controller = AndroidPushController(
        session: session,
        openInbox: () {
          opens++;
        },
      );
      controller.start();
      await tester.pump();
      expect(opens, 0);
      session.signIn();
      await tester.pump();
      await tester.pump();
      expect(opens, 1);
      controller.dispose();
      session.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'denied notification permission leaves attendance session signed in without registration',
    (tester) async {
      final session = PushTestSession()..signIn();
      var requests = 0;
      messenger.setMockMethodCallHandler(channel, (call) async => false);
      final controller = AndroidPushController(
        session: session,
        openInbox: () {},
        createApi: (base, access) {
          requests++;
          throw StateError('No API call expected');
        },
      );
      controller.start();
      await tester.pump();
      expect(session.signedIn, isTrue);
      expect(requests, 0);
      controller.dispose();
      session.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'iOS does not initialize Android FCM or call registration endpoint',
    (tester) async {
      final session = PushTestSession()..signIn();
      var calls = 0;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls++;
        return null;
      });
      final controller = AndroidPushController(
        session: session,
        openInbox: () {},
      );
      controller.start();
      await tester.pump();
      expect(calls, 0);
      controller.dispose();
      session.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.iOS}),
  );
}
