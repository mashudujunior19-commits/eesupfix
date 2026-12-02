import 'package:auto_route/auto_route.dart';
import 'package:data/auth/repository/auth_repository.dart';
import 'package:data/kasipool_timeline/kasipool_timeline_repository.dart';
import 'package:data/role_assignments/repository/role_assignments_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ui/src/core/extensions/bg_image_deco_ext.dart';
import 'package:ui/src/core/extensions/context_alerts_ext.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:ui/src/core/widgets/fullscreen_error_widget.dart';
import 'package:ui/src/core/widgets/fullscreen_loading_shimmer.dart';
import 'package:ui/src/core/extensions/bottom_sheet_context_ext.dart';
import 'package:ui/src/core/widgets/safe_network_image.dart';
import 'package:ui/src/views/kasipool_timeline/ui/kasipool_order_timeline.dart';
import 'package:ui/src/views/orders/tracking/ui/collection_pin_widgets.dart';
import 'package:ui/src/views/role_assignments/cubit/role_checklist_cubit.dart';
import 'package:ui/src/views/role_assignments/ui/order_received_screen.dart';
import 'package:data/role_assignments/models/order_receipt.dart';

/// What someone with a role on a KasiPool order (receiver, packer, ...)
/// sees: the items bought, as a checklist they can tick off. Prices are
/// never shown here (the data source doesn't return them).
@RoutePage()
class RoleChecklistScreen extends StatelessWidget {
  const RoleChecklistScreen({
    super.key,
    required this.eesupoolOrderId,
    this.orderId,
    this.title,
    this.role,
  });

  final int eesupoolOrderId;

  /// A member order's id, or null for the whole bulk order.
  final int? orderId;
  final String? title;
  final String? role;

  /// Dispatcher (or Packer & Dispatcher) of one member order: hands it over
  /// with the customer's collection PIN.
  bool get _isDispatcher =>
      orderId != null && (role ?? '').toLowerCase().contains('dispatcher');

  /// A Packer & Dispatcher must finish packing first (the server only issues
  /// the PIN then); a Dispatcher who doesn't pack can enter it whenever.
  bool _canEnterPin(RoleChecklistLoaded state) {
    final packs = (role ?? '').toLowerCase().contains('packer');
    return !packs || state.packingComplete || state.allChecked;
  }

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => RoleChecklistCubit(
        context.read<RoleAssignmentsRepository>(),
        eesupoolOrderId,
        orderId,
        timeline: KasiPoolTimelineRepository(
          context.read<AuthRepository>(),
          GetIt.I.get<SupabaseClient>(),
        ),
      )..load(),
      child: Scaffold(
        appBar: AppBar(
          leading: const BackButton(),
          title: Text(title ?? 'Checklist'),
        ),
        body: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: context.bgImage,
          child: BlocConsumer<RoleChecklistCubit, RoleChecklistState>(
            listenWhen: (_, state) =>
                state is RoleChecklistLoaded && state.saveError != null,
            listener: (context, state) {
              context.snackBarError((state as RoleChecklistLoaded).saveError!);
            },
            builder: (context, state) {
              return switch (state) {
                RoleChecklistLoading() => const FullScreenLoadingShimmer(),
                RoleChecklistError(:final exception) =>
                  FullScreenError(exception: exception),
                RoleChecklistLoaded(:final items) when items.isEmpty =>
                  FullScreenError(
                    isError: false,
                    exception: EESUpException(
                      message: 'No items have been bought on this order yet.',
                    ),
                  ),
                RoleChecklistLoaded() => RefreshIndicator(
                    onRefresh: context.read<RoleChecklistCubit>().load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(15, 10, 15, 40),
                      children: [
                        _Header(
                          role: role,
                          checked: state.checkedCount,
                          total: state.items.length,
                          status: state.collected
                              ? 'Handed over to the customer'
                              : state.packingComplete
                                  ? 'Packing complete'
                                  : null,
                        ),
                        // Bulk-order receivers (not packers etc.) also get the
                        // "Order Received" checklist once the warehouse has
                        // dispatched, and the date + PIN after confirming.
                        if (orderId == null)
                          _ReceiptEntry(eesupoolOrderId: eesupoolOrderId),
                        for (final item in state.items)
                          Card(
                            color: Colors.white,
                            elevation: 0,
                            margin: const EdgeInsets.only(top: 8),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                              side: BorderSide(color: Colors.grey.shade200),
                            ),
                            child: CheckboxListTile(
                              value: state.isTicked(item),
                              onChanged: state.locked
                                  ? null
                                  : (_) => context
                                      .read<RoleChecklistCubit>()
                                      .toggle(item),
                              secondary: SafeNetworkImage(
                                item.imageUrl,
                                width: 44,
                                height: 44,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              title: Text(
                                item.name,
                                style: context.textTheme.labelMedium?.copyWith(
                                  decoration: state.isTicked(item)
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              subtitle: Text(
                                [
                                  'Qty ${item.quantity}',
                                  if (item.size != null &&
                                      item.size!.trim().isNotEmpty)
                                    item.size!,
                                ].join('  ·  '),
                                style: context.textTheme.bodySmall,
                              ),
                            ),
                          ),
                        // Asked for once: after the PIN is accepted the order is
                        // collected and this button is gone for good.
                        if (_isDispatcher && !state.collected) ...[
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            onPressed: _canEnterPin(state)
                                ? () async {
                                    final cubit =
                                        context.read<RoleChecklistCubit>();
                                    final done =
                                        await context.showBottomSheetDialog(
                                      child: CollectionPinEntryDialog(
                                          orderId: orderId!),
                                    );
                                    if (done == true) cubit.markCollected();
                                  }
                                : null,
                            icon: const Icon(Icons.pin_outlined),
                            label: const Text(
                                "Confirm collection with the customer's PIN"),
                          ),
                          if (!_canEnterPin(state))
                            Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                'Tick every item first. The customer\'s PIN is '
                                'issued once packing is complete.',
                                textAlign: TextAlign.center,
                                style: context.textTheme.bodySmall,
                              ),
                            ),
                        ],
                        const SizedBox(height: 16),
                        Card(
                          color: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                            side: BorderSide(color: Colors.grey.shade200),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: KasiPoolOrderTimeline(
                              eesupoolOrderId: eesupoolOrderId,
                              highlightOrderId: orderId,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              };
            },
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.role,
    required this.checked,
    required this.total,
    this.status,
  });

  final String? role;
  final int checked;
  final int total;

  /// "Packing complete" / "Handed over to the customer", when it applies.
  final String? status;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (role != null)
            Text(
              'Your role: $role',
              style: context.textTheme.labelMedium?.copyWith(fontSize: 15),
            ),
          const SizedBox(height: 6),
          Text(
            status == null
                ? '$checked of $total items checked'
                : '$checked of $total items checked  ·  $status',
            style: context.textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: total == 0 ? 0 : checked / total,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
          ),
        ],
      ),
    );
  }
}

/// "Order Received" entry for a bulk order. The button only appears once the
/// warehouse has dispatched the order; the delivery date and PIN are offered
/// to the KasiPool admin and to receivers who have confirmed.
class _ReceiptEntry extends StatefulWidget {
  const _ReceiptEntry({required this.eesupoolOrderId});
  final int eesupoolOrderId;

  @override
  State<_ReceiptEntry> createState() => _ReceiptEntryState();
}

class _ReceiptEntryState extends State<_ReceiptEntry> {
  late Future<ReceiptState?> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<ReceiptState?> _load() async {
    final res = await context
        .read<RoleAssignmentsRepository>()
        .fetchReceiptState(widget.eesupoolOrderId);
    return res.fold((_) => null, (r) => r);
  }

  Future<void> _open() async {
    final repo = context.read<RoleAssignmentsRepository>();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RepositoryProvider.value(
          value: repo,
          child: OrderReceivedScreen(eesupoolOrderId: widget.eesupoolOrderId),
        ),
      ),
    );
    if (mounted) setState(() => _future = _load());
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ReceiptState?>(
      future: _future,
      builder: (context, snap) {
        final s = snap.data;
        if (s == null) return const SizedBox.shrink();

        final String? label;
        if (s.canConfirm) {
          label = 'Order Received';
        } else if (s.isReceiver && s.isConfirmed || s.isAdmin) {
          label = 'Delivery date & PIN';
        } else {
          label = null;
        }
        if (label == null) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: FilledButton.icon(
            onPressed: _open,
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
            ),
            icon: const Icon(Icons.inventory_2_outlined),
            label: Text(label),
          ),
        );
      },
    );
  }
}
