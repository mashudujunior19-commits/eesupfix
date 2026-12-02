import 'package:data/auth/models/profile.dart';
import 'package:data/auth/models/user_role.dart';
import 'package:data/get_involved/models/profile_switch_state.dart';
import 'package:data/get_involved/repository/get_involved_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui/src/views/menu/switch_profile_screen.dart';

class MockGetInvolvedRepository extends Mock implements GetInvolvedRepository {}

Map<String, dynamic> row(
  String id,
  String name, {
  bool active = false,
  int referral = 14900,
  String? owner = 'Hloni Sehlabaka',
}) =>
    {
      'submission_id': id,
      'business_user_id': active ? 'acct-$id' : null,
      'business_name': name,
      'referral_code': referral,
      'is_active': active,
      'owner_name': owner,
    };

void main() {
  group('ProfileSwitchState.fromProfileRows', () {
    test('lists every business, oldest first, with none in use', () {
      final s = ProfileSwitchState.fromProfileRows([
        row('a', 'fitted rsa'),
        row('b', "TAYANDA'S JUMP"),
      ]);

      expect(s.available, isTrue);
      expect(s.businessActive, isFalse);
      expect(s.businesses.map((b) => b.name), ['fitted rsa', "TAYANDA'S JUMP"]);
      expect(s.businessName, 'fitted rsa'); // the first, while individual
      expect(s.ownerName, 'Hloni Sehlabaka');
      expect(s.activeBusiness, isNull);
    });

    test('knows which business is in use', () {
      final s = ProfileSwitchState.fromProfileRows([
        row('a', 'fitted rsa'),
        row('b', "TAYANDA'S JUMP", active: true),
      ]);

      expect(s.businessActive, isTrue);
      expect(s.activeBusiness!.id, 'b');
      expect(s.businessName, "TAYANDA'S JUMP");
    });

    test('no businesses means there is nothing to switch to', () {
      final s = ProfileSwitchState.fromProfileRows(const []);
      expect(s.available, isFalse);
      expect(s.businesses, isEmpty);
    });

    test('a blank business name falls back to a readable one', () {
      final s = ProfileSwitchState.fromProfileRows([row('a', '   ')]);
      expect(s.businesses.single.name, 'My business');
    });

    test('a blank owner name is treated as missing', () {
      final s = ProfileSwitchState.fromProfileRows([row('a', 'X', owner: ' ')]);
      expect(s.ownerName, isNull);
    });
  });

  group('ProfileSwitchState.fromLegacyRow (database without several businesses)',
      () {
    test('one business, taken from the single answer', () {
      final s = ProfileSwitchState.fromLegacyRow({
        'available': true,
        'active_profile': 'individual',
        'business_name': 'Old Business',
      });
      expect(s.available, isTrue);
      expect(s.businesses, hasLength(1));
      expect(s.businesses.single.name, 'Old Business');
      expect(s.businesses.single.id, isEmpty);
      expect(s.businessActive, isFalse);
    });

    test('not available means no business at all', () {
      final s = ProfileSwitchState.fromLegacyRow({
        'available': false,
        'active_profile': 'individual',
        'business_name': null,
      });
      expect(s.businesses, isEmpty);
    });
  });

  group('Switch profile screen', () {
    late MockGetInvolvedRepository repo;

    final person = Profile(
      userId: 'owner-1',
      role: UserRole.Ubuntunist,
      isVerified: true,
      firstName: 'Hloni',
      lastName: 'Sehlabaka',
    );

    setUp(() {
      repo = MockGetInvolvedRepository();
    });

    Future<void> open(WidgetTester tester, ProfileSwitchState state,
        {Profile? profile}) async {
      when(() => repo.profileSwitchState()).thenAnswer((_) async => Right(state));
      await tester.pumpWidget(
        MaterialApp(
          home: RepositoryProvider<GetInvolvedRepository>.value(
            value: repo,
            child: SwitchProfileScreen(profile: profile ?? person),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows the individual profile and one row per business',
        (tester) async {
      await open(
        tester,
        ProfileSwitchState.fromProfileRows([
          row('a', 'fitted rsa'),
          row('b', "TAYANDA'S JUMP"),
        ]),
      );

      expect(find.text('Hloni Sehlabaka'), findsOneWidget);
      expect(find.text('fitted rsa'), findsOneWidget);
      expect(find.text("TAYANDA'S JUMP"), findsOneWidget);
      expect(find.text('Business profile'), findsNWidgets(2));
      expect(find.text('2 of 5 businesses'), findsOneWidget);
      // Only the profile in use (the individual one) has the tick.
      expect(find.byIcon(Icons.check_circle), findsOneWidget);
    });

    testWidgets('names the person while a business is in use', (tester) async {
      final fromBusiness = Profile(
        userId: 'business-1',
        role: UserRole.Corporate,
        isVerified: true,
        corpName: 'fitted rsa',
      );
      await open(
        tester,
        ProfileSwitchState.fromProfileRows([
          row('a', 'fitted rsa', active: true),
          row('b', "TAYANDA'S JUMP"),
        ]),
        profile: fromBusiness,
      );

      expect(find.text('Hloni Sehlabaka'), findsOneWidget);
      expect(find.text('My individual profile'), findsNothing);
    });

    testWidgets('tapping another business asks the server for that business',
        (tester) async {
      when(() => repo.switchProfile(
            toBusiness: any(named: 'toBusiness'),
            businessId: any(named: 'businessId'),
            fromBusiness: any(named: 'fromBusiness'),
          )).thenAnswer((_) async => Left(EESUpException(message: 'stop here')));

      await open(
        tester,
        ProfileSwitchState.fromProfileRows([
          row('a', 'fitted rsa', active: true),
          row('b', "TAYANDA'S JUMP"),
        ]),
      );

      await tester.tap(find.text("TAYANDA'S JUMP"));
      await tester.pumpAndSettle();
      expect(find.text("Switch to TAYANDA'S JUMP?"), findsOneWidget);
      await tester.tap(find.text('Switch'));
      await tester.pumpAndSettle();

      verify(() => repo.switchProfile(
            toBusiness: true,
            businessId: 'b',
            fromBusiness: true,
          )).called(1);

      // The failure shows an error snack bar; let its timers run out.
      await tester.pump(const Duration(seconds: 10));
      await tester.pump(const Duration(seconds: 2));
    });

    testWidgets('the business already in use cannot be chosen again',
        (tester) async {
      await open(
        tester,
        ProfileSwitchState.fromProfileRows([
          row('a', 'fitted rsa', active: true),
          row('b', "TAYANDA'S JUMP"),
        ]),
      );

      await tester.tap(find.text('fitted rsa'));
      await tester.pumpAndSettle();

      expect(find.text('Switch to fitted rsa?'), findsNothing);
    });
  });
}
