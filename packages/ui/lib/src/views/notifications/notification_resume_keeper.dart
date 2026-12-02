import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:ui/src/views/notifications/bloc/notifications_bloc.dart';

/// Brings the live notification stream back whenever the app returns to the
/// foreground. A phone drops the realtime connection while the app is in the
/// background, and notifications would otherwise only show up after a restart.
class NotificationResumeKeeper extends StatefulWidget {
  const NotificationResumeKeeper({super.key, required this.child});

  final Widget child;

  @override
  State<NotificationResumeKeeper> createState() =>
      _NotificationResumeKeeperState();
}

class _NotificationResumeKeeperState extends State<NotificationResumeKeeper>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<NotificationsBloc>().add(NotificationStreamStarted());
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
