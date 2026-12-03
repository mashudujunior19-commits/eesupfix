import 'package:auto_route/auto_route.dart';
import 'package:ui/app_route.gr.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:ui/src/core/extensions/sizedbox_ext.dart';
import 'package:ui/src/views/shop/checkout/bloc/checkout_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:rive/rive.dart';

class ResultStep extends StatelessWidget {
  const ResultStep({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CheckoutBloc, CheckoutState>(
      builder: (context, state) {
        if (state is CheckoutCompleted) {
          if (!state.isSuccess) {
            return _failed(context);
          }
          return _SuccessView(orderId: state.orderId);
        } else {
          return _failed(context);
        }
      },
    );
  }

  Column _failed(BuildContext context) {
    return Column(
      children: [
        150.sH,
        const SizedBox(
          height: 100,
          child: RiveAnimation.asset(
            'assets/animations/error.riv',
          ),
        ),
        15.sH,
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text(
            'Finish',
            style: TextStyle(
              color: Colors.redAccent,
            ),
          ),
        )
      ],
    );
  }
}

/// Shows the success animation and the order number, and stays until the
/// member taps Finish, so the number can be noted (Pack BUG-074).
class _SuccessView extends StatelessWidget {
  const _SuccessView({required this.orderId});

  final int? orderId;

  void _goHome(BuildContext context) {
    // The cart was cleared when the order was placed; go back to the main page.
    context.router.pushAll([const OverviewRoute()]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        150.sH,
        const SizedBox(
          height: 100,
          child: RiveAnimation.asset(
            'assets/animations/success.riv',
          ),
        ),
        15.sH,
        if (orderId != null) ...[
          Text(
            'Order placed',
            style: context.textTheme.labelLarge,
          ),
          5.sH,
          SelectableText(
            'Order #$orderId',
            style: context.textTheme.labelMedium?.copyWith(fontSize: 16),
          ),
          10.sH,
        ],
        TextButton(
          onPressed: () => _goHome(context),
          child: const Text('Finish'),
        )
      ],
    );
  }
}
