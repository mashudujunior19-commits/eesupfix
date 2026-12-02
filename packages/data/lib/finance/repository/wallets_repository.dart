import 'package:data/auth/models/user_role.dart';
import 'package:data/auth/repository/auth_repository.dart';
import 'package:data/finance/models/investment_project.dart';
import 'package:data/finance/models/kasilift_organisation.dart';
import 'package:data/finance/models/payout_request.dart';
import 'package:data/finance/models/profit_allocation.dart';
import 'package:data/utils/eesup_exception.dart';
import 'package:either_dart/either.dart';
import 'package:data/finance/models/transaction.dart';
import 'package:data/finance/models/wallet.dart';
import 'package:data/finance/data_source/wallet_data_source.dart';

import '../models/wallet_balance.dart';

class WalletsRepository {
  final AuthRepository _authRepo;
  final WalletDataSource _dataSource;

  WalletsRepository(this._dataSource, this._authRepo);

  Future<Either<EESUpException, List<Wallet>>> fetchWallets() async {
    final results = await _authRepo.executeFutureWithAuth((id) async {
      final wallets = await _dataSource.fetchWallets(id);
      return wallets;
    });
    return results;
  }

  /// True when the signed-in user is an approved Kasi Lift organisation.
  /// A failed lookup counts as false, so the Income wallet stays hidden.
  Future<bool> isKasiliftOrganisation() async {
    final result = await _authRepo.executeFutureWithAuth((id) async {
      return _dataSource.isKasiliftOrganisation(id);
    });
    return result.fold((_) => false, (v) => v);
  }

  /// True when the signed-in user is a corporate account that is strictly an
  /// NPO, which gets the Income and Wealth wallets as well as Retail. A failed
  /// lookup counts as false.
  Future<bool> isNpoCorporate() async {
    final result = await _authRepo.executeFutureWithAuth((id) async {
      return _dataSource.isNpoCorporate(id);
    });
    return result.fold((_) => false, (v) => v);
  }

  Future<Either<EESUpException, Wallet>> fetchWalletById(int walletId) async {
    final result = await _authRepo.executeFutureWithAuth((id) async {
      final wallet = await _dataSource.fetchWalletById(id, walletId);
      return wallet;
    });
    return result;
  }

  Future<Either<EESUpException, Wallet>> fetchWalletByUserIdAndType(
      String type) async {
    final result = await _authRepo.executeFutureWithAuth((id) async {
      final wallet = await _dataSource.fetchWalletByUserIdAndType(id, type);
      return wallet;
    });
    return result;
  }

  Future<Either<EESUpException, Wallet>> fetchCrowdfundWallet() async {
    final results = await _authRepo.executeFutureWithAuth((id) async {
      final wallets = await _dataSource.fetchCrowdfundWallet(id);
      return wallets;
    });
    return results;
  }

  Future<Either<EESUpException, List<Transaction>>> fetchWalletTransactions(
    int id,
  ) async {
    final results = await _authRepo.executeFutureWithAuth((_) async {
      final transactions = await _dataSource.fetchWalletTransactions(id, 100);
      return transactions;
    });
    return results;
  }

  // Future<Either<EESUpException, List<dynamic>>> searchTransferBeneficiary(
  //   String query,
  // ) async {
  //   if (query.isEmpty) {
  //     return Left(EESUpException(message: 'Type to search for beneficiary'));
  //   }
  //   final results = await _authRepo.executeFutureWithAuth((id) async {
  //     final found = await _dataSource.searchTransferBeneficiary(query);
  //     return found.where((e) => e['user_id'] != id).toList();
  //   });
  //   return results;
  // }
  Future<Either<EESUpException, List<dynamic>>> searchTransferBeneficiary(
    String query,
  ) async {
    if (query.isEmpty) {
      return Left(EESUpException(message: 'Type to search for beneficiary'));
    }
    final results = await _authRepo.executeFutureWithAuth((id) async {
      final found = await _dataSource.searchTransferBeneficiary(query);
      return found;
    });
    return results;
  }

  Future<Either<EESUpException, int?>> transferFundsWalletToWallet({
    required int fromWalletId,
    required int toWalletId,
    required double amount,
    required String toRef,
    required String fromRef,
  }) async {
    final results = await _authRepo.executeFutureWithAuth((_) async {
      final id = await _dataSource.transferFundsWalletToWallet(
        fromWalletId: fromWalletId,
        toWalletId: toWalletId,
        amount: amount,
        toRef: toRef,
        fromRef: fromRef,
      );
      return id;
    });
    return results;
  }

  Future<Either<EESUpException, ProfitAllocation>> fetchProfitAllocations(
      UserRole? role) async {
    if (role == null) {
      return Left(
        EESUpException(message: 'You profile could not be loaded'),
      );
    }

    final results = await _authRepo.executeFutureWithAuth((id) async {
      final found = await _dataSource.fetchProfitAllocation(role);
      return found;
    });
    return results;
  }

  Future<Either<EESUpException, bool>> createPayoutRequest(
    PayoutRequest request,
  ) async {
    final results = await _authRepo.executeFutureWithAuth((_) async {
      final found = await _dataSource.createPayoutRequest(request);
      return found;
    });
    return results;
  }

  Future<Either<EESUpException, List<KasiliftOrganisation>>>
      fetchKasiliftOrganisations() async {
    return _authRepo.executeFutureWithAuth(
        (_) => _dataSource.fetchKasiliftOrganisations());
  }

  Future<Either<EESUpException, List<InvestmentProject>>>
      fetchFundableProjects() async {
    return _authRepo
        .executeFutureWithAuth((_) => _dataSource.fetchFundableProjects());
  }

  Future<Either<EESUpException, int>> commitToProject({
    required int fromWalletId,
    required int projectId,
    required double amount,
  }) async {
    return _authRepo.executeFutureWithAuth(
      (_) => _dataSource.commitToProject(
        fromWalletId: fromWalletId,
        projectId: projectId,
        amount: amount,
      ),
    );
  }

  /// Pending order earnings for one wallet (0 when there are none, or when
  /// the lookup fails: it only adds a note to the wallet screen).
  Future<double> fetchPendingEarnings(int walletId) async {
    final result = await _authRepo.executeFutureWithAuth((_) async {
      return _dataSource.fetchPendingEarnings();
    });
    return result.fold((_) => 0.0, (m) => m[walletId] ?? 0.0);
  }

  Future<Either<EESUpException, WalletBalance>> fetchWalletBalances(
      String walletType) async {
    try {
      final result = await _authRepo.executeFutureWithAuth((id) async {
        return await _dataSource.fetchWalletBalances(id, walletType);
      });

      // Ensure the result is not null before wrapping it in Right
      return result.fold(
        (failure) => Left(failure), // If Left, propagate the error
        (walletBalance) {
          if (walletBalance != null) {
            return Right(walletBalance);
          } else {
            return Left(EESUpException(message: "Wallet balance not found."));
          }
        },
      );
    } catch (e) {
      return Left(
          EESUpException(message: "Failed to fetch wallet balance: $e"));
    }
  }
}
