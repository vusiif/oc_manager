import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';

void main() {
  runApp(
    ProviderScope(
      // All data is local, so a failed query will not succeed by waiting;
      // surface the error instead of using Riverpod's automatic retry.
      retry: (_, _) => null,
      child: const App(checkForUpdates: true),
    ),
  );
}
