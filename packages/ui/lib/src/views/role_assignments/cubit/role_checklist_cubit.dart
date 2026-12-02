import 'package:data/kasipool_timeline/kasipool_timeline_repository.dart';
import 'package:data/role_assignments/models/checklist_item.dart';
import 'package:data/role_assignments/repository/role_assignments_repository.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

sealed class RoleChecklistState {}

final class RoleChecklistLoading extends RoleChecklistState {}

final class RoleChecklistError extends RoleChecklistState {
  final EESUpException exception;
  RoleChecklistError(this.exception);
}

final class RoleChecklistLoaded extends RoleChecklistState {
  final List<ChecklistItem> items;

  /// Set when the last tick couldn't be saved (the tick is rolled back).
  final String? saveError;

  /// The customer's collection PIN was entered and the order handed over.
  final bool collected;

  /// The order's packing checklist has been completed (by its Packer).
  final bool packingComplete;

  RoleChecklistLoaded(
    this.items, {
    this.saveError,
    this.collected = false,
    this.packingComplete = false,
  });

  /// Once packing is complete or the order is handed over there is nothing
  /// left to tick: every item counts as checked and the list is read-only.
  bool get locked => collected || packingComplete;

  bool isTicked(ChecklistItem item) => locked || item.isChecked;

  int get checkedCount => items.where(isTicked).length;

  bool get allChecked => items.isNotEmpty && checkedCount == items.length;

  RoleChecklistLoaded copyWith({
    List<ChecklistItem>? items,
    String? saveError,
    bool? collected,
    bool? packingComplete,
  }) =>
      RoleChecklistLoaded(
        items ?? this.items,
        saveError: saveError,
        collected: collected ?? this.collected,
        packingComplete: packingComplete ?? this.packingComplete,
      );
}

class RoleChecklistCubit extends Cubit<RoleChecklistState> {
  RoleChecklistCubit(
    this._repository,
    this.eesupoolOrderId,
    this.orderId, {
    KasiPoolTimelineRepository? timeline,
  })  : _timeline = timeline,
        super(RoleChecklistLoading());

  final RoleAssignmentsRepository _repository;
  final KasiPoolTimelineRepository? _timeline;
  final int eesupoolOrderId;
  final int? orderId;

  /// Loads the checklist. A refresh keeps the list on screen while the new
  /// one loads (no shimmer flash), and a failed refresh keeps the old list and
  /// reports the error instead of replacing it with an error page.
  Future<void> load() async {
    final previous = state is RoleChecklistLoaded
        ? (state as RoleChecklistLoaded)
        : null;
    if (previous == null) emit(RoleChecklistLoading());
    final result = await _repository.fetchChecklist(eesupoolOrderId, orderId);
    final progress = await _orderProgress();
    result.fold(
      (l) => emit(previous == null
          ? RoleChecklistError(l)
          : previous.copyWith(saveError: l.message)),
      (r) => emit(RoleChecklistLoaded(
        r,
        collected: progress.collected ?? previous?.collected ?? false,
        packingComplete:
            progress.packingComplete ?? previous?.packingComplete ?? false,
      )),
    );
  }

  /// What the timeline says about this member order. Null values mean "could
  /// not tell" (no timeline, or it failed), so the caller keeps what it had.
  Future<({bool? collected, bool? packingComplete})> _orderProgress() async {
    final timeline = _timeline;
    final id = orderId;
    if (timeline == null || id == null) {
      return (collected: null, packingComplete: null);
    }
    final res = await timeline.getTimeline(eesupoolOrderId);
    return res.fold(
      (_) => (collected: null, packingComplete: null),
      (t) {
        for (final o in t.orders) {
          if (o.orderId != id) continue;
          return (
            collected: o.status == 'Collected' || o.collectedAt != null,
            packingComplete: o.checklistCompletedAt != null,
          );
        }
        return (collected: null, packingComplete: null);
      },
    );
  }

  /// The customer's PIN was just accepted: show it at once, then confirm with
  /// the server.
  Future<void> markCollected() async {
    final current = state;
    if (current is RoleChecklistLoaded) {
      emit(current.copyWith(collected: true));
    }
    await load();
  }

  Future<void> toggle(ChecklistItem item) async {
    final current = state;
    if (current is! RoleChecklistLoaded || current.locked) return;

    final checked = !item.isChecked;
    RoleChecklistLoaded withTick(bool value) {
      final now = state as RoleChecklistLoaded;
      return now.copyWith(items: [
        for (final i in now.items)
          i.productId == item.productId ? i.copyWith(isChecked: value) : i,
      ]);
    }

    emit(withTick(checked));
    final result = await _repository.setChecklistItem(
      eesupoolOrderId: eesupoolOrderId,
      orderId: orderId,
      productId: item.productId,
      checked: checked,
    );
    final failed = result.fold<String?>((l) => l.message, (_) => null);
    if (failed != null) {
      emit(withTick(!checked).copyWith(saveError: failed));
      return;
    }

    // The last tick completes packing: the server issues the PIN and logs it,
    // so ask what the order looks like now instead of guessing.
    if ((state as RoleChecklistLoaded).allChecked) {
      final progress = await _orderProgress();
      final latest = state;
      if (latest is RoleChecklistLoaded && progress.packingComplete != null) {
        emit(latest.copyWith(
          packingComplete: progress.packingComplete,
          collected: progress.collected,
        ));
      }
    }
  }
}
