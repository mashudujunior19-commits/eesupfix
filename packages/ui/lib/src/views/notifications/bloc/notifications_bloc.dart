import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:data/notifications/models/notification.dart';
import 'package:data/notifications/repository/notification_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:meta/meta.dart';

part 'notifications_event.dart';
part 'notifications_state.dart';

class NotificationsBloc extends Bloc<NotificationsEvent, NotificationsState> {
  final NotificationRepo _repo;
  List<Notification> notifications = [];
  StreamSubscription<Either<EESUpException, List<Notification>>>? _stream;

  NotificationsBloc(this._repo) : super(NotificationsInitial()) {
    // Starting again replaces the running stream, so this can be sent on
    // sign-in and on every app resume to bring the live connection back
    // (the first start happens before anyone has signed in).
    on<NotificationStreamStarted>((event, emit) async {
      await _stream?.cancel();
      if (event.reset) {
        notifications = [];
        emit(NotificationsInitial());
      }
      _stream = _repo.streamNotifications().listen(
            (results) => add(_NotificationsReceived(results)),
            onError: (Object error, StackTrace stack) => addError(error, stack),
          );
    });
    on<NotificationsCleared>((event, emit) async {
      await _stream?.cancel();
      _stream = null;
      notifications = [];
      emit(NotificationsInitial());
    });
    on<_NotificationsReceived>((event, emit) {
      event.results.fold((left) {
        emit(NotificationsError(left));
      }, (right) {
        notifications = right;
        emit(NotificationsStreaming(right));
      });
    });
    on<NotificationRespondedEvent>((event, emit) {
      notifications = [
        for (final n in notifications)
          if (n.id == event.notificationId && n.data != null)
            n.copyWith(
              data: n.data!.copyWith(response: event.response),
              seenAt: n.seenAt ?? DateTime.now(),
            )
          else
            n
      ];
      emit(NotificationsStreaming(List.of(notifications)));
    });
    // Notifications are never deleted from the app: viewing one only flags it
    // as seen. Old ones are purged server-side after 30 days.
    on<MarkNotificationsSeenEvent>((event, emit) async {
      final now = DateTime.now();
      final ids = event.notificationIds.toSet();
      notifications = [
        for (final n in notifications)
          if (ids.contains(n.id) && n.seenAt == null)
            n.copyWith(seenAt: now)
          else
            n
      ];
      emit(NotificationsStreaming(List.of(notifications)));
      for (final id in ids) {
        await _repo.markSeen(id);
      }
    });
  }

  @override
  Future<void> close() async {
    await _stream?.cancel();
    return super.close();
  }
}
