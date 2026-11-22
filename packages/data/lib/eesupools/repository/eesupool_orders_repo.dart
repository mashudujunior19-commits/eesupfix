import 'package:data/orders/models/order_product.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:data/eesupools/models/eesupool_order.dart';
import 'package:data/eesupools/models/consolidation_candidate.dart';
import 'package:data/eesupools/models/receiver_role.dart';
import '../models/eesupool_settings.dart';
import 'eesupool_repo.dart';

extension EESUpoolOrdersRepo on EESUpoolRepository {
  Future<Either<EESUpException, List<EESUpoolOrder>>> fetchEESUpoolOrders(
    int poolId,
    int limit,
  ) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchEESUpoolOrders(poolId, limit);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, List<EESUpoolOrder>>>
      fetchOpenEESUpoolOrders() async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.fetchUserOpenEESUpoolOrders(id);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, bool>> createOrder(EESUpoolOrder order) async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.createEESUpoolOrder(order);
    });

    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  /// Members of the pool who cannot hold a role. On any failure nobody is
  /// hidden: the database still refuses the assignment itself.
  Future<Set<String>> roleIneligibleMemberIds(int poolId) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchRoleIneligibleMemberIds(poolId);
    });
    return result.fold((_) => <String>{}, (ids) => ids);
  }

  /// Closes the order. The database checks the admin and the minimum, writes
  /// the "order closed" timeline entry and opens the next order.
  Future<Either<EESUpException, bool>> closePoolOrder(int orderId) async {
    final result = await authRepository.executeFutureWithAuth((_) async {
      await dataSource.closePoolOrder(orderId);
      return true;
    });
    return result.fold((l) => Left(l), (r) => Right(r));
  }

  Future<Either<EESUpException, bool>> updateOrder(EESUpoolOrder order) async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.updateEESUpoolOrder(order);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, EESUpoolOrder?>> fetchOpenOrder(
      int poolId) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchEESUpoolOpenOrder(poolId);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  /// Fetches the KasiPool order an individual buyer's order belongs to (see
  /// `Order.eesupoolOrderId`), so its own order-tracking screen can show
  /// the KasiPool's delivery date and progress.
  Future<Either<EESUpException, EESUpoolOrder?>> fetchEESUpoolOrderById(
    int orderId,
  ) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchEESUpoolOrderById(orderId);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  /// Updates the role assigned to each bulk order receiver (see
  /// [EESUpoolOrder.receiverRoles]).
  Future<Either<EESUpException, bool>> updateOrderReceiverRoles(
    int orderId,
    Map<String, ReceiverRole> roles,
  ) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.updateOrderReceiverRoles(orderId, roles);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, List<ConsolidationCandidate>>>
      fetchConsolidationCandidates(int orderId) async {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchConsolidationCandidates(orderId);
    });
  }

  Future<Either<EESUpException, void>> consolidateOrders(
    int orderId,
    int targetOrderId,
  ) async {
    return authRepository.executeFutureWithAuth((_) {
      return dataSource.consolidateOrders(orderId, targetOrderId);
    });
  }

  Future<Either<EESUpException, bool>> updateOrderAssignments(
    List<MemberOrderAssignment> assignments,
    int orderId,
  ) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.updateMemberOrderAssignments(assignments, orderId);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, List<OrderProduct>>> fetchPoolOrderProducts(
      int orderId) async {
    final result = await authRepository.executeFutureWithAuth((_) {
      return dataSource.fetchPoolOrderProducts(orderId);
    });
    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, EESUpoolSettings?>>
      fetchEESUpoolSettings() async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.getEesupoolSettings(id);
    });

    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, bool>> updateMemberCount(
    int poolId,
    num count,
  ) async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.updateMemberCount(poolId, id, count);
    });

    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }

  Future<Either<EESUpException, bool>> removeAdmin(
    int poolId,
  ) async {
    final result = await authRepository.executeFutureWithAuth((id) {
      return dataSource.removeAdmin(poolId, id);
    });

    return result.fold(
      (l) => Left(l),
      (r) => Right(r),
    );
  }
}
