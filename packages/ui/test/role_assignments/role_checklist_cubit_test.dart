import 'package:data/kasipool_timeline/kasipool_timeline_repository.dart';
import 'package:data/kasipool_timeline/models/kasipool_timeline.dart';
import 'package:data/role_assignments/models/checklist_item.dart';
import 'package:data/role_assignments/repository/role_assignments_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui/src/views/role_assignments/cubit/role_checklist_cubit.dart';

class MockRoleAssignmentsRepository extends Mock
    implements RoleAssignmentsRepository {}

class MockTimelineRepository extends Mock implements KasiPoolTimelineRepository {}

ChecklistItem item(int id, {bool checked = false}) => ChecklistItem(
      productId: id,
      name: 'Item $id',
      size: null,
      imageUrl: null,
      category: null,
      quantity: 1,
      isChecked: checked,
    );

KasiPoolTimeline timeline({
  String status = 'Placed',
  DateTime? collectedAt,
  DateTime? checklistCompletedAt,
}) =>
    KasiPoolTimeline(
      eesupoolOrderId: 5,
      eesupoolName: 'Pool',
      status: 'Open',
      stage: 'open',
      stageLabel: 'Open',
      isAdmin: false,
      events: const [],
      orders: [
        KasiPoolTimelineOrder(
          orderId: 7,
          customerName: 'Customer',
          status: status,
          collectedAt: collectedAt,
          checklistCompletedAt: checklistCompletedAt,
        ),
      ],
    );

void main() {
  late MockRoleAssignmentsRepository repo;
  late MockTimelineRepository timelineRepo;

  RoleChecklistCubit cubit() =>
      RoleChecklistCubit(repo, 5, 7, timeline: timelineRepo);

  void stubChecklist(List<ChecklistItem> items) {
    when(() => repo.fetchChecklist(5, 7))
        .thenAnswer((_) async => Right(items));
  }

  void stubTimeline(KasiPoolTimeline t) {
    when(() => timelineRepo.getTimeline(5)).thenAnswer((_) async => Right(t));
  }

  setUp(() {
    repo = MockRoleAssignmentsRepository();
    timelineRepo = MockTimelineRepository();
  });

  group('a collected order', () {
    test('shows every item ticked and read-only, even with no ticks stored',
        () async {
      stubChecklist([item(1), item(2)]);
      stubTimeline(timeline(status: 'Collected', collectedAt: DateTime(2026)));

      final c = cubit();
      await c.load();

      final s = c.state as RoleChecklistLoaded;
      expect(s.collected, isTrue);
      expect(s.locked, isTrue);
      expect(s.checkedCount, 2);
      expect(s.allChecked, isTrue);
    });

    test('ticking does nothing once locked', () async {
      stubChecklist([item(1), item(2)]);
      stubTimeline(timeline(status: 'Collected', collectedAt: DateTime(2026)));

      final c = cubit();
      await c.load();
      await c.toggle(item(1));

      verifyNever(() => repo.setChecklistItem(
            eesupoolOrderId: any(named: 'eesupoolOrderId'),
            orderId: any(named: 'orderId'),
            productId: any(named: 'productId'),
            checked: any(named: 'checked'),
          ));
    });

    test('markCollected hides the PIN step at once and then confirms',
        () async {
      stubChecklist([item(1)]);
      stubTimeline(timeline());
      final c = cubit();
      await c.load();
      expect((c.state as RoleChecklistLoaded).collected, isFalse);

      stubTimeline(timeline(status: 'Collected', collectedAt: DateTime(2026)));
      await c.markCollected();

      expect((c.state as RoleChecklistLoaded).collected, isTrue);
    });
  });

  group('packing', () {
    test('an order with finished packing counts as fully ticked', () async {
      stubChecklist([item(1), item(2)]);
      stubTimeline(timeline(checklistCompletedAt: DateTime(2026)));

      final c = cubit();
      await c.load();

      final s = c.state as RoleChecklistLoaded;
      expect(s.packingComplete, isTrue);
      expect(s.collected, isFalse);
      expect(s.checkedCount, 2);
    });

    test('ticking the last item learns that packing is now complete',
        () async {
      stubChecklist([item(1, checked: true), item(2)]);
      stubTimeline(timeline());
      when(() => repo.setChecklistItem(
            eesupoolOrderId: 5,
            orderId: 7,
            productId: 2,
            checked: true,
          )).thenAnswer((_) async => const Right(null));

      final c = cubit();
      await c.load();
      expect((c.state as RoleChecklistLoaded).allChecked, isFalse);

      stubTimeline(timeline(checklistCompletedAt: DateTime(2026)));
      await c.toggle(item(2));

      final s = c.state as RoleChecklistLoaded;
      expect(s.allChecked, isTrue);
      expect(s.packingComplete, isTrue);
    });

    test('a failed tick is rolled back and reported', () async {
      stubChecklist([item(1)]);
      stubTimeline(timeline());
      when(() => repo.setChecklistItem(
            eesupoolOrderId: 5,
            orderId: 7,
            productId: 1,
            checked: true,
          )).thenAnswer(
          (_) async => Left(EESUpException(message: 'No connection')));

      final c = cubit();
      await c.load();
      await c.toggle(item(1));

      final s = c.state as RoleChecklistLoaded;
      expect(s.items.single.isChecked, isFalse);
      expect(s.saveError, 'No connection');
    });
  });

  test('a failed timeline lookup does not break the checklist', () async {
    stubChecklist([item(1)]);
    when(() => timelineRepo.getTimeline(5))
        .thenAnswer((_) async => Left(EESUpException(message: 'offline')));

    final c = cubit();
    await c.load();

    final s = c.state as RoleChecklistLoaded;
    expect(s.items, hasLength(1));
    expect(s.collected, isFalse);
    expect(s.locked, isFalse);
  });
}
