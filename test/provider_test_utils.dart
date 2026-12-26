import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

/// Awaits [future] while keeping its provider listened to until [container] is
/// disposed.
///
/// Riverpod pauses a stream provider nobody listens to, so a bare
/// `container.read(streamProvider.future)` never completes.
Future<T> listenAndAwait<T>(
  ProviderContainer container,
  ProviderListenable<Future<T>> future,
) => container.listen(future, (_, _) {}).read();
