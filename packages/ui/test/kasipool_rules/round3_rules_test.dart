import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui/src/core/themes/towris_brand.dart';
import 'package:ui/src/views/auth/register/cubit/register_form.dart';
import 'package:ui/src/views/auth/sign_in/ui/sign_in_screen.dart';

void main() {
  group('2. sign-in header', () {
    Future<void> pump(WidgetTester tester) => tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: SignInHeader()),
          ),
        );

    testWidgets('shows TOWRIS, large, in black and green', (tester) async {
      await pump(tester);
      await tester.pumpAndSettle();

      final name = tester.widget<Text>(find.byKey(const Key('sign_in_brand_name')));
      expect(name.data, 'TOWRIS');
      expect(name.style!.fontSize, greaterThanOrEqualTo(46));
      expect(name.style!.color, TowrisBrand.neon);

      final header = tester.widget<Container>(find.byType(Container).first);
      expect((header.decoration as BoxDecoration).color, TowrisBrand.black);
    });

    testWidgets('has no truck image and no white in the header', (tester) async {
      await pump(tester);
      await tester.pumpAndSettle();

      // No van / truck picture.
      final images = tester.widgetList<Image>(find.byType(Image));
      for (final image in images) {
        final provider = image.image;
        expect(provider is AssetImage ? provider.assetName : '',
            isNot(contains('van')));
      }

      // Every colour used in the header is black or green: no white.
      final texts = tester.widgetList<Text>(find.byType(Text));
      for (final t in texts) {
        final c = t.style?.color;
        expect(c, isNotNull);
        expect(c!.value, isNot(Colors.white.value));
      }
      final filters = tester.widgetList<ColorFiltered>(find.byType(ColorFiltered));
      for (final f in filters) {
        expect(f.colorFilter.toString(), isNot(contains('ffffffff')));
      }
    });
  });

  group('5. cell phone number at registration', () {
    test('a phone registration uses that phone as the cell number', () {
      final form = RegisterForm.initial().copyWith(phone: '27821234567');
      expect(form.cell, '27821234567');
      expect(form.toJson()['cell_number'], '27821234567');
    });

    test('an email registration uses the separate cell number', () {
      final form = RegisterForm.initial()
          .copyWith(email: 'a@b.co', cellNumber: '27821234567');
      expect(form.cell, '27821234567');
      expect(form.toJson()['cell_number'], '27821234567');
    });

    test('without a cell number there is none to save', () {
      final form = RegisterForm.initial().copyWith(email: 'a@b.co');
      expect(form.cell, isNull);
      expect(form.toJson()['cell_number'], isNull);
    });

    test('a blank cell number counts as missing', () {
      final form = RegisterForm.initial()
          .copyWith(email: 'a@b.co', cellNumber: '   ', phone: ' ');
      expect(form.cell, isNull);
    });

    test('corporate registrations carry the cell number too', () {
      final form = RegisterForm.initial()
          .copyWith(isCorp: true, corpName: 'Acme', cellNumber: '27821234567');
      expect(form.toJson()['cell_number'], '27821234567');
    });
  });
}
