import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'app/router.dart';
import 'constants/app_info.dart';
import 'data/data_store.dart';
import 'data/duplicate_visits.dart';
import 'data/overview_data.dart';
import 'firebase_options.dart';
import 'services/session.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Clean addresses (/projections, not /#/projections), so a link pasted
  // into a chat reads like a normal page address. Firebase Hosting will
  // need one "rewrite" rule for this at deploy time (step 12).
  usePathUrlStrategy();

  // While this awaits, the HTML boot loader in web/index.html is what the
  // person sees. It's removed on Flutter's first frame.
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);

  Session.instance.start();
  // Starts the live farmer listeners when someone signs in, drops them on
  // sign-out. Shared by every page, so moving around costs no extra reads.
  DataStore.instance.bindTo(Session.instance);
  // The Overview's own visits (its period + comparison + trend weeks).
  OverviewData.instance.bindTo(Session.instance);
  // Admins: duplicate visits in the last 13 weeks, for the sidebar badge.
  DuplicateWatch.instance.bindTo(Session.instance);
  runApp(const PiggeryWebApp());
}

// Built once for the app's lifetime (see buildRouter). A top-level final is
// created lazily, on first use inside build(), which is safely after
// Firebase.initializeApp above.
final _router = buildRouter(Session.instance);

class PiggeryWebApp extends StatelessWidget {
  const PiggeryWebApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: _router,
    );
  }
}