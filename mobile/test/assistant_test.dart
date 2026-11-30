import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:freso_field/assistant_screen.dart';

void main() {
  String output(num kg, String kgQuote, String cropQuote) =>
      jsonEncode({'kg': kg, 'kgQuote': kgQuote, 'cropQuote': cropQuote});

  test('grounds crop and quantity in Hindi and English', () {
    final hindi = verifyHarvestReading(
      output(275, '२७५ किलो', 'आलू'),
      'मेरे खेत में २७५ किलो आलू तैयार हैं।',
    );
    expect((hindi.crop, hindi.kg), ('Potato', 275.0));
    final english = verifyHarvestReading(
      output(1250.5, '1,250.5 kg', 'tomatoes'),
      'Ready for pickup: 1,250.5 kg tomatoes.',
    );
    expect((english.crop, english.kg), ('Tomato', 1250.5));
  });

  test('rejects invented words, weights, conflicting crops and quantities', () {
    for (final entry in [
      ('2 kg onion', output(4, '2 kg', 'onion')),
      ('2 kg tamatar', output(2, '2 kg', 'tomato')),
      ('2 kg onions + potatoes', output(2, '2 kg', 'onions')),
      ('2 kg onion and 3 kg onion', output(2, '2 kg', 'onion')),
      ('1,25 kg aloo', output(125, '1,25 kg', 'aloo')),
      ('20 kg aloo', output(2, '2 kg', 'aloo')),
      ('1/2 kg aloo', output(2, '2 kg', 'aloo')),
    ]) {
      expect(
        () => verifyHarvestReading(entry.$2, entry.$1),
        throwsFormatException,
      );
    }
  });

  testWidgets(
    'applies a reviewed reading and shows the Nano 4 response model',
    (tester) async {
      const channel = MethodChannel('app.freso.field/assistant');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var source = 'in_cloud';
      var supportedModelAvailable = true;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => switch (call.method) {
          'cloudEnabled' => false,
          'prepare' => {'state': 'AVAILABLE', 'model': 'nano-v4-fast'},
          'extract' =>
            supportedModelAvailable
                ? {
                    'source': source,
                    'model': 'nano-v4-full',
                    'text': output(25, '25 kg', 'onions'),
                  }
                : {'state': 'UNAVAILABLE'},
          _ => null,
        },
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      (String, double)? applied;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantScreen(
              crop: 'Tomato',
              kg: 500,
              market: 'Lucknow',
              buyer: '',
              onApply: (crop, kg) => applied = (crop, kg),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Prepare device model'));
      await tester.pumpAndSettle();
      expect(find.text('Ready on this phone · nano-v4-fast'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'I have 25 kg onions');
      await tester.tap(find.text('Read on this phone'));
      await tester.pumpAndSettle();
      expect(find.text('Use in sale planner'), findsNothing);
      source = 'on_device';
      supportedModelAvailable = false;
      await tester.tap(find.text('Read on this phone'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Gemini Nano 4 is unavailable'),
        findsOneWidget,
      );
      expect(find.text('Use in sale planner'), findsNothing);
      supportedModelAvailable = true;
      await tester.tap(find.text('Read on this phone'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Firebase on_device · nano-v4-full'),
        findsOneWidget,
      );
      final apply = find.text('Use in sale planner');
      await tester.ensureVisible(apply);
      expect(applied, isNull);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(applied, ('Onion', 25.0));
    },
  );
  testWidgets(
    'asks for a cloud draft once, sending only the confirmed lot and preferences',
    (tester) async {
      const channel = MethodChannel('app.freso.field/assistant');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final requests = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'cloudEnabled') return false;
        requests.add(call);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AssistantScreen(
              crop: 'Potato',
              kg: 250.5,
              buyer: '19.25',
              market: 'Selected private label',
              hindi: true,
              onApply: (_, _) {},
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Private harvest note');
      expect(requests, isEmpty);
      final draft = find.text('Firebase क्लाउड से ड्राफ्ट बनाएँ');
      await tester.ensureVisible(draft);
      await tester.tap(draft);
      await tester.pumpAndSettle();
      expect(requests, hasLength(1));
      expect(requests.single.method, 'openBuyerEnquiry');
      expect(requests.single.arguments, {
        'crop': 'Potato',
        'kg': 250.5,
        'pickup': true,
        'lang': 'hi',
      });
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        'Private harvest note',
      );
    },
  );
}
