part of 'notifications_bloc.dart';

@immutable
sealed class NotificationsEvent {}

final class NotificationStreamStarted extends NotificationsEvent {
  /// True when a different person may now be signed in (sign-in, switching
  /// profile): the previous person's list is dropped first, so it is never
  /// shown to them. False for a plain reconnect on app resume.
  final bool reset;

  NotificationStreamStarted({this.reset = false});
}

/// The person signed out: stop listening and forget their notifications.
final class NotificationsCleared extends NotificationsEvent {}

/// A batch from the live notification stream (internal to the bloc).
final class _NotificationsReceived extends NotificationsEvent {
  final Either<EESUpException, List<Notification>> results;

  _NotificationsReceived(this.results);
}

final class MarkNotificationsSeenEvent extends NotificationsEvent {
  final List<int> notificationIds;

  MarkNotificationsSeenEvent(this.notificationIds);
}

/// An invite / join request was answered: record the outcome on its
/// notification right away (the database does the same, this just avoids
/// waiting for the realtime update).
final class NotificationRespondedEvent extends NotificationsEvent {
  final int notificationId;
  final String response;

  NotificationRespondedEvent(this.notificationId, this.response);
}
