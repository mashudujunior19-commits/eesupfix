import 'dart:async';

import 'package:data/notifications/models/notification.dart';
import 'package:data/notifications/repository/notification_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:ui/src/views/notifications/bloc/notifications_bloc.dart';

class MockNotificationRepo extends Mock implements NotificationRepo {}

Notification note(int id, String title) => Notification(
      id: id,
      title: title,
      createdAt: DateTime(2026, 12, 1),
      type: NotificationType.from('general'),
    );

void main() {
  late MockNotificationRepo repo;
  late StreamController<Either<EESUpException, List<Notification>>> live;

  setUp(() {
    repo = MockNotificationRepo();
    live = StreamController<Either<EESUpException, List<Notification>>>();
    when(() => repo.streamNotifications()).thenAnswer((_) => live.stream);
  });

  tearDown(() => live.close());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('shows what the live stream delivers', () async {
    final bloc = NotificationsBloc(repo)..add(NotificationStreamStarted());
    await settle();

    live.add(Right([note(1, 'First')]));
    await settle();

    expect(bloc.state, isA<NotificationsStreaming>());
    expect(bloc.notifications.map((n) => n.title), ['First']);
    await bloc.close();
  });

  test('a new sign-in never shows the previous person\'s notifications',
      () async {
    final bloc = NotificationsBloc(repo)..add(NotificationStreamStarted());
    await settle();
    live.add(Right([note(1, 'Private to person A')]));
    await settle();
    expect(bloc.notifications, isNotEmpty);

    // Person B signs in on the same phone: the list is dropped at once, before
    // anything for B has arrived.
    live = StreamController<Either<EESUpException, List<Notification>>>();
    bloc.add(NotificationStreamStarted(reset: true));
    await settle();

    expect(bloc.notifications, isEmpty);
    expect(bloc.state, isA<NotificationsInitial>());
    await bloc.close();
  });

  test('a plain reconnect keeps the list while the stream comes back',
      () async {
    final bloc = NotificationsBloc(repo)..add(NotificationStreamStarted());
    await settle();
    live.add(Right([note(1, 'Kept')]));
    await settle();

    live = StreamController<Either<EESUpException, List<Notification>>>();
    bloc.add(NotificationStreamStarted());
    await settle();

    expect(bloc.notifications.map((n) => n.title), ['Kept']);
    await bloc.close();
  });

  test('signing out forgets the notifications and stops listening', () async {
    final bloc = NotificationsBloc(repo)..add(NotificationStreamStarted());
    await settle();
    live.add(Right([note(1, 'Private')]));
    await settle();

    bloc.add(NotificationsCleared());
    await settle();

    expect(bloc.notifications, isEmpty);
    expect(bloc.state, isA<NotificationsInitial>());
    // Anything the old stream still sends is ignored.
    live.add(Right([note(2, 'Late')]));
    await settle();
    expect(bloc.notifications, isEmpty);
    await bloc.close();
  });
}
