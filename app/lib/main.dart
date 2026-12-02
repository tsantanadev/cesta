import 'package:drift_flutter/drift_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'src/account/preferences_controller.dart';
import 'src/api/api_transport.dart';
import 'src/api/generated/cesta_api.dart';
import 'src/app.dart';
import 'src/auth/firebase_auth_gateway.dart';
import 'src/config/app_config.dart';
import 'src/db/app_database.dart';
import 'src/sync/network_status.dart';

/// Optional backend base URL override (`--dart-define=API_BASE_URL=...`),
/// e.g. `http://10.0.2.2:8080` on the Android emulator or `http://<mac>.local:8080`
/// on a physical iPhone. When omitted, defaults to the active flavor's backend.
const _apiBaseUrlOverride = String.fromEnvironment('API_BASE_URL');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Reads flavor-specific google-services.json / GoogleService-Info.plist (infra/auth-setup.sh).
  await Firebase.initializeApp();
  final apiBaseUrl = resolveApiBaseUrl(flavor: appFlavor, apiBaseUrlOverride: _apiBaseUrlOverride);
  final auth = FirebaseAuthGateway();
  final api = CestaApi(createApiTransport(baseUrl: apiBaseUrl, idToken: auth.idToken)).api;
  final database = AppDatabase(driftDatabase(name: 'cesta'));
  final preferences = await PreferencesController.load(database);
  runApp(CestaApp(api: api, auth: auth, database: database, network: DeviceNetworkStatus(), preferences: preferences));
}
