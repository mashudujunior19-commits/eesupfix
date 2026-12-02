import 'package:ui/src/core/themes/towris_brand.dart';
import 'package:data/auth/data_source/auth_supabase_data_source.dart';
import 'package:data/auth/data_source/profile_supabase_impl.dart';
import 'package:data/auth/repository/auth_repository.dart';
import 'package:data/auth/repository/profile_repository.dart';
import 'package:data/direct_messages/direct_messages_repository.dart';
import 'package:data/eesupools/data_source/eesupool_supabase_impl.dart';
import 'package:data/eesupools/repository/eesupool_repo.dart';
import 'package:data/get_involved/data_source/get_involved_supabase_impl.dart';
import 'package:data/get_involved/repository/get_involved_repository.dart';
import 'package:data/finance/data_source/wallet_supabase_impl.dart';
import 'package:data/finance/repository/payment_gateway_repository.dart';
import 'package:data/finance/repository/wallets_repository.dart';
import 'package:data/role_assignments/data_source/role_assignments_data_source.dart';
import 'package:data/role_assignments/repository/role_assignments_repository.dart';
import 'package:data/geolocation/data_source/geo_supabase_impl.dart';
import 'package:data/geolocation/repository/geo_repository.dart';
import 'package:data/notifications/data_source/notification_supabase_impl.dart';
import 'package:data/notifications/repository/notification_repository.dart';
import 'package:data/notifications/repository/survey_repository.dart';
import 'package:data/orders/data_source/orders_supabase_impl.dart';
import 'package:data/orders/repository/order_repository.dart';
import 'package:data/partners/data_source/partner_supabase_impl.dart';
import 'package:data/partners/repository/partner_repository.dart';
import 'package:data/shopping/data_source/shopping_supabase_impl.dart';
import 'package:data/shopping/repository/shopping_repository.dart';
import 'package:data/surveys/data_source/survey_supabase_impl.dart';
import 'package:ui/app_route.dart';
import 'package:ui/src/core/env/app_type.dart';
import 'package:ui/src/core/extensions/context_environment_ext.dart';
import 'package:ui/src/core/themes/eesup_light_theme.dart';
import 'package:ui/src/core/themes/my_kasi_light_theme.dart';
import 'package:ui/app_route.gr.dart';
import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:get_it/get_it.dart';
import 'package:loader_overlay/loader_overlay.dart';
import 'package:loading_animation_widget/loading_animation_widget.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:ui/src/views/auth/profile/bloc/edit_profile_bloc.dart';
import 'package:ui/src/views/auth/profile/bloc/profile_bloc.dart';
import 'package:ui/src/views/auth/intro/intro_seen.dart';
import 'package:ui/src/views/auth/sign_in/bloc/auth_bloc.dart';
import 'package:ui/src/views/finances/allocations/bloc/profit_allocation_bloc.dart';
import 'package:ui/src/views/finances/wallets/bloc/wallets_bloc.dart';
import 'package:ui/src/views/notifications/bloc/notifications_bloc.dart';
import 'package:ui/src/views/notifications/notification_resume_keeper.dart';
import 'package:ui/src/views/shop/browsing/bloc/products_filter_bloc.dart';
import 'package:ui/src/views/shop/cart/bloc/cart_bloc.dart';

import 'src/views/auth/profile/bloc/version_control_bloc.dart';

class MainApp extends StatelessWidget {
  MainApp({super.key});
  final _appRouter = AppRouter();

  final _authRepo = RepositoryProvider(
    create: (context) => AuthRepository(
      supaSource: AuthSupabaseDataSource(
        client: GetIt.I.get<SupabaseClient>(),
      ),
    ),
  );

  final _shoppingRepo = RepositoryProvider(
    create: (context) => ShoppingRepository(
      ShoppingSupabaseImp(
        GetIt.I.get<SupabaseClient>(),
      ),
      context.read<AuthRepository>(),
    ),
  );

  final _eesupoolRepo = RepositoryProvider(
    create: (context) => EESUpoolRepository(
      authRepository: context.read<AuthRepository>(),
      dataSource: EESUpoolSupabaseImp(
        client: GetIt.I.get<SupabaseClient>(),
      ),
    ),
  );

  final _ordersRepo = RepositoryProvider(
    create: (context) => OrderRepository(
      OrdersSupabaseImpl(GetIt.I.get<SupabaseClient>()),
      context.read<AuthRepository>(),
    ),
  );

  final _profileRepo = RepositoryProvider(
    create: (context) => ProfileRepository(
      context.read<AuthRepository>(),
      ProfileSupabaseImpl(GetIt.I.get<SupabaseClient>()),
    ),
  );

  final _geoRepo = RepositoryProvider(
    create: (context) => GeoRepository(
      GeoSupabaseImpl(
        GetIt.I.get<SupabaseClient>(),
        dotenv.env['GEOAPIFY_API_KEY'] ?? '',
      ),
      context.read<AuthRepository>(),
    ),
  );

  final _walletsRepo = RepositoryProvider(
    create: (context) => WalletsRepository(
      WalletSupabaseImpl(GetIt.I.get<SupabaseClient>()),
      context.read<AuthRepository>(),
    ),
  );

  final _paymentGatewayRepo = RepositoryProvider(
    create: (context) => PaymentGatewayRepo(
      context.read<AuthRepository>(),
      WalletSupabaseImpl(GetIt.I.get<SupabaseClient>()),
    ),
  );

  final _partnerRepository = RepositoryProvider(
    create: (context) => PartnerRepository(
      PartnerSupabaseImpl(GetIt.I.get<SupabaseClient>()),
      context.read<AuthRepository>(),
    ),
  );

  final _getInvolvedRepository = RepositoryProvider(
    create: (context) => GetInvolvedRepository(
      authRepository: context.read<AuthRepository>(),
      dataSource: GetInvolvedSupabaseImpl(
        client: GetIt.I.get<SupabaseClient>(),
      ),
    ),
  );

  final _surveysRepository = RepositoryProvider(
    create: (context) => SurveyRepository(
      SurveySupabaseImpl(GetIt.I.get<SupabaseClient>()),
      context.read<AuthRepository>(),
    ),
  );

  final _notificationRepo = RepositoryProvider(
    create: (context) => NotificationRepo(
      context.read<AuthRepository>(),
      NotificationSupabaseImpl(GetIt.I.get<SupabaseClient>()),
    ),
  );

  final _directMessagesRepo = RepositoryProvider(
    create: (context) => DirectMessagesRepository(
      context.read<AuthRepository>(),
      GetIt.I.get<SupabaseClient>(),
    ),
  );

  final _roleAssignmentsRepo = RepositoryProvider(
    create: (context) => RoleAssignmentsRepository(
      context.read<AuthRepository>(),
      RoleAssignmentsDataSource(GetIt.I.get<SupabaseClient>()),
    ),
  );

  /// True while the animated landing screen is showing (or the router has not
  /// shown anything yet). That screen decides where to go next once its
  /// sequence has played, so a signed-out user must not be sent to sign-in
  /// before the animation has run.
  bool _isOnLanding() {
    try {
      final name = _appRouter.current.name;
      // The intro pages are for signed-out users too; don't jump past them.
      return name == StartUpRoute.name || name == IntroRoute.name;
    } catch (_) {
      return true;
    }
  }

  @override
  Widget build(BuildContext context) {
    ///get the correct theme based on the app type (eesup or my kasi)
    final theme = context.environment.app == AppType.eesup
        ? eesupLightTheme
        : myKasiLightTheme;

    return MultiRepositoryProvider(
      providers: [
        _authRepo,
        _profileRepo,
        _shoppingRepo,
        _eesupoolRepo,
        _ordersRepo,
        _geoRepo,
        _walletsRepo,
        _paymentGatewayRepo,
        _partnerRepository,
        _surveysRepository,
        _notificationRepo,
        _getInvolvedRepository,
        _roleAssignmentsRepo,
        _directMessagesRepo,
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(
            create: (context) =>
                AuthBloc(context.read<AuthRepository>())..add(AppStarted()),
          ),
          BlocProvider(
            create: (context) => ProfileBloc(
              context.read<ProfileRepository>(),
            ),
          ),
          BlocProvider(
            create: (context) => EditProfileBloc(
              context.read<ProfileRepository>(),
            ),
          ),
          BlocProvider(
            create: (context) => VersionControlBloc(
              context.read<ProfileRepository>(),
            ),
          ),
          BlocProvider(
            create: (context) => NotificationsBloc(
              context.read<NotificationRepo>(),
            )..add(NotificationStreamStarted()),
          ),
          BlocProvider(
            create: (context) => ProfitAllocationBloc(
              context.read<ProfileRepository>(),
              context.read<WalletsRepository>(),
            )..add(ProfitAllocationsFetched()),
          ),
          BlocProvider(
            create: (context) => ProfileBloc(
              ProfileRepository(
                context.read<AuthRepository>(),
                ProfileSupabaseImpl(
                  GetIt.I.get<SupabaseClient>(),
                ),
              ),
            ),
          ),
          BlocProvider(
              create: (context) =>
                  CartBloc(context.read<ShoppingRepository>())),
          BlocProvider(
            create: (context) => WalletsBloc(context.read<WalletsRepository>()),
          ),
          BlocProvider(
            create: (context) => ProductsFilterBloc(),
          ),
        ],

        ///This is the global loader overlay, it is used to show a loading animation
        child: GlobalLoaderOverlay(
          useDefaultLoading: false,
          overlayWidgetBuilder: (progress) {
            return const _LoadingAnimation(
              key: Key('global_loading_animation'),
            );
          },
          child: BlocListener<AuthBloc, AuthBlocState>(
            listener: (context, state) async {
              ///This bloc listner is used to listen to the state of the auth bloc
              ///and navigate to the appropriate screen
              if (state is UnAuthenticated) {
                // The next person to sign in on this phone must never see the
                // previous person's notifications.
                context.read<NotificationsBloc>().add(NotificationsCleared());
              }
              if (state is UnAuthenticated && !_isOnLanding()) {
                _appRouter.replaceAll([const SignInRoute()]);
              }
              // Someone has signed in on this device, so it no longer gets
              // the new-user intro.
              if (state is Authenticated) {
                IntroSeen.markSeen();
                // The stream first started at launch, before anyone had signed
                // in, so it never delivered. Start it for this user now.
                context.read<NotificationsBloc>().add(NotificationStreamStarted(reset: true));
              }
            },
            child: NotificationResumeKeeper(
              child: MaterialApp.router(
              debugShowCheckedModeBanner: false,
              theme: theme,
              routerConfig: _appRouter.config(),
              builder: (context, child) {
                final mediaQuery = MediaQuery.of(context);
                // Phone layouts are kept to a readable column on wide screens
                // (desktop web, tablets). MediaQuery reports the column's
                // width so every layout adapts to the space it really has.
                const maxContentWidth = 720.0;
                final width = mediaQuery.size.width;
                final contentWidth =
                    width > maxContentWidth ? maxContentWidth : width;
                final content = MediaQuery(
                  data: mediaQuery.copyWith(
                    size: Size(contentWidth, mediaQuery.size.height),
                    textScaler: mediaQuery.textScaler.clamp(
                      minScaleFactor: 0.9,
                      maxScaleFactor: 1.2,
                    ),
                  ),
                  child: child!,
                );
                if (width <= maxContentWidth) return content;
                return ColoredBox(
                  color: theme.scaffoldBackgroundColor,
                  child: Center(
                    child: ClipRect(
                      child: SizedBox(width: contentWidth, child: content),
                    ),
                  ),
                );
              },
            ),
            ),
          ),
        ),
      ),
    );
  }
}

class _LoadingAnimation extends StatelessWidget {
  const _LoadingAnimation({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Container(
        width: 80,
        height: 80,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Center(
          child: LoadingAnimationWidget.discreteCircle(
            color: TowrisBrand.green,
            secondRingColor: Colors.red,
            thirdRingColor: Colors.blue,
            size: 30,
          ),
        ),
      ),
    );
  }
}
