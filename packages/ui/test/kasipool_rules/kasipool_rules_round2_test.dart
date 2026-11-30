import 'package:data/finance/models/wallet.dart';
import 'package:data/kasipool_timeline/models/kasipool_timeline.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ui/src/core/widgets/verified_badge.dart';
import 'package:ui/src/views/eesupools/ui/tabs/orders/ui/close_order_dialog.dart';
import 'package:ui/src/views/finances/wallets/bloc/wallets_bloc.dart';

Wallet _wallet(String type) => Wallet(
      id: 1,
      userId: 'u1',
      balance: 0,
      typeId: type,
      description: type,
      createdAt: DateTime(2026, 1, 1),
      typeCreatedAt: DateTime(2026, 1, 1),
      withdrawals: true,
      deposits: true,
      transfers: true,
      shopping: true,
      isActive: true,
      requireRsaId: false,
      sortNumber: 1,
    );

Map<String, dynamic> _event(int id, String stage, String at) => {
      'id': id,
      'stage': stage,
      'label': stage,
      'occurred_at': at,
    };

void main() {
  group('1. corporate verified badge', () {
    test('shows only for a corporate whose verification is confirmed', () {
      expect(
          showsCorporateVerifiedBadge(isCorporate: true, isVerified: true),
          isTrue);
      // Pending (not verified yet) or unknown: no badge.
      expect(
          showsCorporateVerifiedBadge(isCorporate: true, isVerified: false),
          isFalse);
      expect(showsCorporateVerifiedBadge(isCorporate: true, isVerified: null),
          isFalse);
      // Not a corporate: this rule does not apply.
      expect(
          showsCorporateVerifiedBadge(isCorporate: false, isVerified: true),
          isFalse);
    });

    testWidgets('the badge is one labelled widget', (tester) async {
      await tester.pumpWidget(
          const MaterialApp(home: Scaffold(body: VerifiedBadge())));
      expect(find.bySemanticsLabel('Verified account'), findsOneWidget);
    });
  });

  group('3. income wallet', () {
    final all = [
      _wallet('retail'),
      _wallet('social'),
      _wallet('income'),
      _wallet('wealth'),
    ];
    List<String> types(List<Wallet> w) => w.map((e) => e.typeId).toList();

    test('a verified individual sees every wallet', () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: true, isCorporate: false, isKasiliftOrg: false)),
        ['retail', 'social', 'income', 'wealth'],
      );
    });

    test('a corporate that is not an NPO or Kasi Lift has Retail and Social',
        () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: true, isCorporate: true, isKasiliftOrg: false)),
        ['retail', 'social'],
      );
    });

    test('an NPO corporate sees Income, Wealth and Retail (and Social)', () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: true, isCorporate: true, isNpo: true)),
        ['retail', 'social', 'income', 'wealth'],
      );
    });

    test('an NPO corporate that is not verified yet still has all three', () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: false, isCorporate: true, isNpo: true)),
        containsAll(['retail', 'income', 'wealth']),
      );
    });

    test('a Kasi Lift organisation sees Income, but not Wealth', () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: true, isCorporate: true, isKasiliftOrg: true)),
        ['retail', 'social', 'income'],
      );
    });

    test('an unverified user sees Retail and Social only', () {
      expect(
        types(visibleWalletsFor(all,
            isVerified: false, isCorporate: false, isKasiliftOrg: false)),
        ['retail', 'social'],
      );
    });
  });

  group('4. close order confirmation', () {
    Future<bool?> open(WidgetTester tester, String tap) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await confirmCloseOrder(context, orderId: 42),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Close this order?'), findsOneWidget);
      expect(find.textContaining('Order #42'), findsOneWidget);
      await tester.tap(find.text(tap));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('"Yes, close order" confirms', (tester) async {
      expect(await open(tester, 'Yes, close order'), isTrue);
    });

    testWidgets('Cancel does not close', (tester) async {
      expect(await open(tester, 'Cancel'), isFalse);
    });

    testWidgets('dismissing the dialog does not close', (tester) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async =>
                  result = await confirmCloseOrder(context, orderId: 7),
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // outside the dialog
      await tester.pumpAndSettle();
      expect(result, isFalse);
    });
  });

  group('5/6. timeline order', () {
    test('events are newest first, oldest last', () {
      final t = KasiPoolTimeline.fromJson({
        'pool_order': {'id': 1},
        'events': [
          _event(1, 'order_placed', '2026-11-20T08:00:00Z'),
          _event(2, 'pool_order_closed', '2026-11-20T12:00:00Z'),
          _event(3, 'delivered', '2026-11-22T09:00:00Z'),
        ],
      });
      expect(t.events.map((e) => e.id), [3, 2, 1]);
    });

    test('events at the same time keep the later one on top', () {
      final t = KasiPoolTimeline.fromJson({
        'pool_order': {'id': 1},
        'events': [
          _event(5, 'processed', '2026-11-20T12:00:00Z'),
          _event(6, 'pool_order_closed', '2026-11-20T12:00:00Z'),
        ],
      });
      expect(t.events.map((e) => e.id), [6, 5]);
    });

    test('a closed order shows its closure first once it is the latest', () {
      final t = KasiPoolTimeline.fromJson({
        'pool_order': {'id': 1},
        'events': [
          _event(1, 'order_placed', '2026-11-20T08:00:00Z'),
          _event(2, 'pool_order_closed', '2026-11-21T08:00:00Z'),
        ],
      });
      expect(t.events.first.stage, 'pool_order_closed');
      expect(t.events.last.stage, 'order_placed');
    });
  });
}
