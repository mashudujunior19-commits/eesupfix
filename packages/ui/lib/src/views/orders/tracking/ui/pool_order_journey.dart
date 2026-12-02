import 'package:data/auth/repository/auth_repository.dart';
import 'package:data/orders/models/order.dart';
import 'package:data/pool_progress/data_source/pool_progress_data_source.dart';
import 'package:data/pool_progress/models/pool_order_progress.dart';
import 'package:data/pool_progress/repository/pool_progress_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ui/src/core/extensions/context_theme_ext.dart';
import 'package:ui/src/core/utils/date_formatter.dart';
import 'package:ui/src/views/pool_progress/cubit/pool_progress_cubit.dart';

/// The five stages a customer sees for a KasiPool order.
enum JourneyStage { placed, warehouse, kasipool, ready, collected }

/// What each stage looks like right now. Pure, so it can be tested without a
/// widget tree.
class JourneyStep {
  const JourneyStep({
    required this.stage,
    required this.label,
    required this.state,
    this.at,
    this.details = const [],
  });

  final JourneyStage stage;
  final String label;
  final JourneyStepState state;
  final DateTime? at;
  final List<JourneyDetail> details;
}

enum JourneyStepState { done, current, pending }

class JourneyDetail {
  const JourneyDetail(this.label, this.at);
  final String label;
  final DateTime? at;
  bool get done => at != null;
}

/// Builds the customer timeline:
///
///   Order placed
///   -> Being processed at the warehouse (packed, ready to load, handed to the
///      driver, handed to the bulk receiver)
///   -> Being processed at the KasiPool (order received, order packed)
///   -> Ready for collection
///   -> Collected
///
/// "Ready for collection" is only reached once the order has been handed over
/// (the driver has delivered it to the bulk receiver) AND it has been packed.
/// Until then the stage stays pending, whatever the order row says.
List<JourneyStep> buildJourney(Order order, PoolOrderProgress? progress) {
  final p = progress ?? const PoolOrderProgress(eesupoolOrderId: 0);

  final handedOver = p.receivedAt != null;
  final packedAtPool = order.packagedAt != null;
  final collected = order.collectedAt != null;
  // Ready only once the code has been handed over AND the order is packed.
  final ready = !collected && handedOver && packedAtPool && order.readyAt != null;

  final warehouseDone = handedOver;
  final poolDone = packedAtPool && handedOver;

  JourneyStepState stateOf({required bool done, required bool previousDone}) =>
      done
          ? JourneyStepState.done
          : (previousDone ? JourneyStepState.current : JourneyStepState.pending);

  return [
    JourneyStep(
      stage: JourneyStage.placed,
      label: 'Order placed',
      state: order.placedAt != null
          ? JourneyStepState.done
          : JourneyStepState.pending,
      at: order.placedAt,
    ),
    JourneyStep(
      stage: JourneyStage.warehouse,
      label: warehouseDone
          ? 'Processed at the warehouse'
          : 'Being processed at the warehouse',
      state: stateOf(done: warehouseDone, previousDone: order.placedAt != null),
      at: p.receivedAt,
      details: [
        JourneyDetail('Order packed', p.packedAt),
        JourneyDetail('Ready to load', p.readyAt),
        JourneyDetail('Handed to the driver', p.departedAt),
        JourneyDetail('Handed to the bulk receiver', p.receivedAt),
      ],
    ),
    JourneyStep(
      stage: JourneyStage.kasipool,
      label: poolDone
          ? 'Processed at your KasiPool'
          : 'Being processed at your KasiPool',
      state: stateOf(done: poolDone, previousDone: warehouseDone),
      at: poolDone ? order.packagedAt : null,
      // Only worth showing once the order has reached the KasiPool.
      details: warehouseDone
          ? [
              JourneyDetail('Order received', p.receivedAt),
              JourneyDetail('Order packed', order.packagedAt),
            ]
          : const [],
    ),
    JourneyStep(
      stage: JourneyStage.ready,
      label: 'Ready for collection',
      state: collected || ready
          ? JourneyStepState.done
          : JourneyStepState.pending,
      at: ready || collected ? order.readyAt : null,
    ),
    JourneyStep(
      stage: JourneyStage.collected,
      label: 'Collected',
      state: collected ? JourneyStepState.done : JourneyStepState.pending,
      at: order.collectedAt,
    ),
  ];
}

/// The customer-facing timeline of a KasiPool order. Refreshes live as the
/// warehouse records its steps.
class PoolOrderJourney extends StatelessWidget {
  const PoolOrderJourney({super.key, required this.order});

  final Order order;

  @override
  Widget build(BuildContext context) {
    return RepositoryProvider(
      create: (context) => PoolProgressRepository(
        context.read<AuthRepository>(),
        PoolProgressDataSource(GetIt.I.get<SupabaseClient>()),
      ),
      child: Builder(
        builder: (context) => BlocProvider(
          create: (context) => PoolProgressCubit(
            context.read<PoolProgressRepository>(),
            order.eesupoolOrderId!,
          )..start(),
          child: BlocBuilder<PoolProgressCubit, PoolProgressState>(
            builder: (context, state) {
              final progress =
                  state is PoolProgressLoaded ? state.progress : null;
              return _JourneyView(steps: buildJourney(order, progress));
            },
          ),
        ),
      ),
    );
  }
}

class _JourneyView extends StatelessWidget {
  const _JourneyView({required this.steps});
  final List<JourneyStep> steps;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < steps.length; i++)
          _StepTile(step: steps[i], isLast: i == steps.length - 1),
      ],
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({required this.step, required this.isLast});
  final JourneyStep step;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final scheme = context.colorScheme;
    final text = Theme.of(context).textTheme;
    final done = step.state == JourneyStepState.done;
    final current = step.state == JourneyStepState.current;
    final muted = Colors.blueGrey.shade300;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 40,
            child: Column(
              children: [
                Container(
                  width: 28,
                  height: 28,
                  decoration: BoxDecoration(
                    color: done
                        ? scheme.primary
                        : scheme.primary.withOpacity(current ? .25 : .1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    done
                        ? Icons.check
                        : (current ? Icons.more_horiz : Icons.circle),
                    size: done || current ? 16 : 6,
                    color: done ? Colors.white : scheme.primary,
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 2,
                      color: done
                          ? scheme.primary
                          : scheme.primary.withOpacity(.15),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    step.label,
                    style: text.labelMedium?.copyWith(
                      color: done || current ? null : muted,
                      fontWeight: current ? FontWeight.w700 : null,
                    ),
                  ),
                  if (step.at != null)
                    Text(
                      DateFormatter.yetAnotherDateFormat2(step.at!),
                      style: text.labelSmall?.copyWith(fontSize: 11),
                    ),
                  // Show what is happening inside the stage while it is the
                  // one in progress, and keep the record once it is done.
                  if (step.details.isNotEmpty && (current || done))
                    for (final d in step.details) _DetailRow(detail: d),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.detail});
  final JourneyDetail detail;

  @override
  Widget build(BuildContext context) {
    final done = detail.done;
    final muted = Colors.blueGrey.shade300;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            done ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 14,
            color: done ? context.colorScheme.primary : muted,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              detail.label,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: done ? null : muted),
            ),
          ),
          if (done)
            Text(
              DateFormatter.yetAnotherDateFormat2(detail.at!),
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}
