import 'package:bloc/bloc.dart';
import 'package:data/finance/models/wallet.dart';
import 'package:data/finance/repository/wallets_repository.dart';
import 'package:meta/meta.dart';
import 'package:data/utils/eesup_exception.dart';

part 'wallets_event.dart';
part 'wallets_state.dart';

bool _isRetailOrSocial(Wallet w) {
  final key = '${w.typeId} ${w.description}'.toLowerCase();
  return key.contains('retail') || key.contains('social');
}

bool _isIncome(Wallet w) =>
    '${w.typeId} ${w.description}'.toLowerCase().contains('income');

bool _isWealth(Wallet w) =>
    '${w.typeId} ${w.description}'.toLowerCase().contains('wealth');

/// Which wallets a user is shown.
/// * A verified individual sees every wallet.
/// * An organisation (corporate) sees Retail and Social. An NPO corporate also
///   sees Income and Wealth, so it has all three standard wallets. A Kasi Lift
///   organisation sees Income too.
/// * Anyone not verified sees Retail and Social.
List<Wallet> visibleWalletsFor(
  List<Wallet> wallets, {
  required bool isVerified,
  required bool isCorporate,
  bool isKasiliftOrg = false,
  bool isNpo = false,
}) {
  if (isVerified && !isCorporate) return List.of(wallets);
  return wallets
      .where((w) =>
          _isRetailOrSocial(w) ||
          (isCorporate && (isNpo || isKasiliftOrg) && _isIncome(w)) ||
          (isCorporate && isNpo && _isWealth(w)))
      .toList();
}

class WalletsBloc extends Bloc<WalletsEvent, WalletsState> {
  final WalletsRepository _walletRepo;
  WalletsBloc(this._walletRepo) : super(WalletsLoading()) {
    // on<WalletsFetched>((event, emit) async {
    //   final results = await _walletRepo.fetchWallets();
    //   results.fold((l) {
    //     emit(WalletsLoadingError(l));
    //   }, (r) {
    //     r.sort((a, b) => a.sortNumber.compareTo(b.sortNumber));
    //     emit(WalletsLoaded(r));
    //   });
    // });
    on<WalletsFetched>((event, emit) async {
      try {
        final walletResults = await _walletRepo.fetchWallets();
        await walletResults.fold(
          (failure) async {
            emit(WalletsLoadingError(failure));
          },
          (wallets) async {
            final updatedWallets =
                await Future.wait(wallets.map((wallet) async {
              final balanceResult =
                  await _walletRepo.fetchWalletBalances(wallet.typeId);
              return balanceResult.fold(
                (failure) {
                  return wallet;
                },
                (walletBalance) {
                  return wallet.copyWith(
                      balance: walletBalance.availableBalance ?? 0.0);
                },
              );
            }));

            // Only organisations need the Kasi Lift and NPO checks.
            final isKasiliftOrg =
                event.isCorporate && await _walletRepo.isKasiliftOrganisation();
            final isNpo = event.isCorporate && await _walletRepo.isNpoCorporate();
            final visibleWallets = visibleWalletsFor(
              updatedWallets,
              isVerified: event.isVerified,
              isCorporate: event.isCorporate,
              isKasiliftOrg: isKasiliftOrg,
              isNpo: isNpo,
            );

            visibleWallets.sort((a, b) => a.sortNumber.compareTo(b.sortNumber));

            if (!emit.isDone) {
              emit(WalletsLoaded(visibleWallets));
            }
          },
        );
      } catch (e) {
        if (!emit.isDone) {
          emit(WalletsLoadingError(EESUpException(
              message: "Failed to fetch wallets and balances: $e")));
        }
      }
    });
  }
}
