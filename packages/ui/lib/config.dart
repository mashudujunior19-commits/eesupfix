import 'package:ui/src/core/env/app_type.dart';
import 'package:ui/src/core/env/environment.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:get_it/get_it.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';
import 'package:onesignal_flutter/onesignal_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

class AppConfig {
  final Flavor environment;

  AppConfig({required this.environment});

  ///Load the appropriate env file based on the app and env
  ///
  Future<void> loadEnv() async {
    final env = environment.type;
    if (env == Environment.development || env == Environment.test) {
      await dotenv.load(fileName: ".dev.env");
    } else if (env == Environment.production) {
      await dotenv.load(fileName: ".env");
    }
  }

  Future<void> intitializeServices() async {
    //final env = environment.type;
    // await Firebase.initializeApp();

    // Initialize Supabase
    await Supabase.initialize(
        url: dotenv.env['SUPABASE_URL'] ?? '',
        anonKey: dotenv.env['SUPABASE_ANON_KEY'] ?? '',
        debug: false,
        realtimeClientOptions:
            const RealtimeClientOptions(logLevel: RealtimeLogLevel.debug)

        // authOptions: FlutterAuthClientOptions(
        //   localStorage:
        //       env == Environment.test ? const EmptyLocalStorage() : null,
        // ),
        );

    //init one signal
    final oneSignalAppId = dotenv.env['ONESIGNAL_APP_ID'] ?? '';
    if (oneSignalAppId.isNotEmpty) {
      try {
        OneSignal.initialize(oneSignalAppId);
      } catch (_) {
        // Push notifications are non-critical; don't block app startup.
      }
    }

    // mapbox_maps_flutter's stable release has no web platform
    // implementation (web support is still alpha), so this is native-only.
    if (!kIsWeb) {
      final mapboxToken = dotenv.env['MAPBOX_ACCESS_TOKEN'] ?? '';
      if (mapboxToken.isNotEmpty) {
        MapboxOptions.setAccessToken(mapboxToken);
      }
    }
  }

  void registerInstances() {
    final getIt = GetIt.I;
    final supabaseClient = Supabase.instance.client;

    // Check by type. `isRegistered(instance: SupabaseClient)` compared against
    // the Type object itself, so it never matched (BUG-004).
    if (!getIt.isRegistered<SupabaseClient>()) {
      getIt.registerSingleton<SupabaseClient>(supabaseClient);
    }

    if (!getIt.isRegistered<Flavor>()) {
      getIt.registerSingleton<Flavor>(environment);
    }
  }

  void setUpSentry(FlutterErrorDetails details) {
    final env = environment.type;
    if (env != Environment.production) {
      Sentry.captureException(details.exception, stackTrace: details.stack);
    }
  }
}

class Flavor {
  final Environment type;
  final AppType app;
  Flavor({required this.type, required this.app});
}
