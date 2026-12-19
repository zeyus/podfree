import 'package:http/http.dart' as http;

import '../settings/app_settings.dart';
import 'updater.dart';

/// A reload gets the latest web version.
Future<Updater?> loadUpdater(AppSettings settings, http.Client client) async =>
    null;
