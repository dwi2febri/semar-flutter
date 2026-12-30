import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:siabsen/core/api.dart';
import 'package:siabsen/core/ui.dart';

void main() {
  test('offline requests return a concise internet message', () async {
    final api = Api(
      client: MockClient(
        (request) async => throw http.ClientException('Failed host lookup'),
      ),
    );
    await expectLater(
      api.send('me'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.message,
          'message',
          'Silakan periksa koneksi internet Anda.',
        ),
      ),
    );
    api.client.close();
  });

  testWidgets('time wheel scrolls and saves a 24-hour time', (tester) async {
    TimeOfDay? chosen;
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => chosen = await showWheelTimePicker(
                context: context,
                initialTime: const TimeOfDay(hour: 7, minute: 45),
              ),
              child: const Text('Buka waktu'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Buka waktu'));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsNothing);
    expect(find.byType(CupertinoDatePicker), findsOneWidget);
    await tester.drag(find.byType(CupertinoPicker).first, const Offset(0, -64));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(chosen, isNotNull);
    expect(chosen!.hour, isNot(7));
    expect(chosen!.minute, 45);
    expect(tester.takeException(), isNull);
  });
}
