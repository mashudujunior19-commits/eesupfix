import 'package:auto_route/auto_route.dart';
import 'package:data/finance/models/payment_method.dart';
import 'package:data/orders/models/order.dart';
import 'package:data/orders/repository/order_repository.dart';
import 'package:ui/src/core/extensions/context_alerts_ext.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:ui/src/core/extensions/sizedbox_ext.dart';
import 'package:ui/app_route.gr.dart';
import 'package:data/utils/double_ext.dart';
import 'package:ui/src/views/shop/checkout/bloc/checkout_bloc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:loader_overlay/loader_overlay.dart';

class SummaryStep extends StatelessWidget {
  const SummaryStep({super.key, required this.tabController});
  final TabController tabController;

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CheckoutBloc, CheckoutState>(
        listener: (BuildContext context, CheckoutState state) {
      if (state is CheckoutLoading) {
        context.loaderOverlay.show();
      } else {
        context.loaderOverlay.hide();
      }

      if (state is CheckoutError) {
        context.snackBarError(state.exception.message);
        _restartCheckout(state.order, context);
      }

      if (state is CheckoutCompleted) {
        tabController.animateTo(tabController.index++);
      }

      if (state is OutstandingPayment) {
        final method = state.paymentMethod;

        switch (method) {
          case PaymentMethod.ozow || PaymentMethod.splitOzow:
            context.router
                .push(OzowRoute(
              reference: state.response.orderId!,
              amount: state.response.outstandingAmount,
              type: "Order",
              bankRef: "${state.response.orderId} TOWRIS",
            ))
                .then((value) {
              if (value == true) {
                context.read<CheckoutBloc>().add(
                      CheckoutFinished(state.response.orderId, true),
                    );
              } else if (value == false) {
                _cancelUnpaidOrder(context, state.response.orderId);
                context.read<CheckoutBloc>().add(
                      CheckoutFinished(state.response.orderId, false),
                    );
              }
              tabController.animateTo(tabController.index + 1);
            });

          case PaymentMethod.yoco || PaymentMethod.splitYoco:
            context.router
                .push(
              YocoPaymentRoute(
                reference: state.response.orderId!,
                amount: state.response.outstandingAmount,
              ),
            )
                .then((value) {
              if (value == false) {
                _cancelUnpaidOrder(context, state.response.orderId);
                _restartCheckout(state.order, context);
              } else {
                Navigator.of(context).pop(true);
              }
            });
          //Ignored
          case PaymentMethod.retailWallet:
        }
      }
    }, builder: (context, state) {
      Order? newOrder;
      double? total;

      if (state is CurrentCheckout) {
        newOrder = state.newOrder;
        total = state.totalToPay();
        // totalProfit = state.profit();
      }
      return ListView(
        padding: const EdgeInsets.only(left: 25, right: 25, top: 30),
        children: [
          Container(
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(10),
                topRight: Radius.circular(10),
              ),
            ),
            child: Column(
              children: [
                const Text('Order Summary'),
                20.sH,
                _LineTile(
                  label: 'Payment method',
                  value: newOrder?.paymentMethod.toString() ?? "No selected",
                ),
                // _LineTile(
                //   label: 'Discount',
                //   value: 'R${discount.toRounded()}',
                // ),
                _LineTile(
                  label: 'Subtotal',
                  value: 'R${newOrder?.value.toRounded() ?? '0.00'}',
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 25),
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(10),
                topRight: Radius.circular(10),
              ),
            ),
            child: Column(
              children: [
                _LineTile(
                  label: 'Delivery fee',
                  value:
                      "R${newOrder?.deliveryFee?.toRounded() ?? 0.00}",
                ),
                _LineTile(
                  label: 'Total',
                  value: "R${total?.toRounded() ?? 0.00}",
                  isBold: true,
                ),
              ],
            ),
          ),
          Image.asset("assets/images/receipt_bottom.png"),
          30.sH,
          ElevatedButton(
            onPressed: () {
              context.read<CheckoutBloc>().add(OrderPlaced());
            },
            child: const Text("Place order"),
          )
        ],
      );
    });
  }

  /// A failed online payment must not leave the order stuck at "Pending"
  /// (BUG-031): cancel it and release its unconfirmed wallet entries. The
  /// server refuses when the payment actually went through.
  void _cancelUnpaidOrder(BuildContext context, int? orderId) {
    if (orderId == null) return;
    context.read<OrderRepository>().cancelUnpaidOrder(orderId);
  }

  void _restartCheckout(Order order, BuildContext context) {
    context.read<CheckoutBloc>().add(
          CheckoutStarted(
            order.products,
          ),
        );
    tabController.animateTo(0);
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({
    required this.label,
    required this.value,
    this.isBold = false,
    this.isVisible = true,
  });
  final String label;
  final String value;
  final bool isBold;
  final bool isVisible;

  @override
  Widget build(BuildContext context) {
    if (!isVisible) return 0.sW;
    return Padding(
      padding: const EdgeInsets.only(left: 10, right: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                label,
                style: context.textTheme.labelSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: isBold ? FontWeight.bold : null,
                ),
              ),
              Text(
                value,
                style: context.textTheme.labelSmall?.copyWith(
                  fontSize: 13,
                  fontWeight: isBold ? FontWeight.bold : null,
                ),
              ),
            ],
          ),
          const Divider(height: 30, thickness: .35),
        ],
      ),
    );
  }
}
