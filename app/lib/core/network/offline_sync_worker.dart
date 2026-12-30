import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/compose/data/offline_outbox_queue.dart';
import '../../features/compose/presentation/compose_providers.dart';
import '../../features/feed/presentation/feed_providers.dart';
import '../../features/map/presentation/controllers/map_controller.dart';
import '../feedback/app_messenger.dart';
import 'connectivity.dart';
import 'network_providers.dart';

class OfflineSyncWorker extends ConsumerStatefulWidget {
  const OfflineSyncWorker({super.key});

  @override
  ConsumerState<OfflineSyncWorker> createState() => _OfflineSyncWorkerState();
}

class _OfflineSyncWorkerState extends ConsumerState<OfflineSyncWorker> {
  NetworkStatus? _lastKnownStatus;
  Timer? _retry;
  int _connection = 0;
  static const _retrySeconds = [5, 15, 60, 300];

  @override
  void dispose() {
    _retry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<NetworkStatus>>(networkStatusProvider, (previous, next) {
      final prevStatus = previous?.valueOrNull ?? _lastKnownStatus;
      final currentStatus = next.valueOrNull;

      // Sync on app start when already online (no flap) and on every
      // offline -> online recovery, so a failed publish is retried.
      final isInitialOnline =
          _lastKnownStatus == null && currentStatus == NetworkStatus.online;
      final recovered = prevStatus == NetworkStatus.offline &&
          currentStatus == NetworkStatus.online;
      if (currentStatus != null) {
        _lastKnownStatus = currentStatus;
      }
      if (currentStatus == NetworkStatus.offline) {
        _retry?.cancel();
        _connection++;
      } else if (isInitialOnline || recovered) {
        _triggerOutboxSync(ref.read(offlineOutboxProvider), ++_connection);
      }
    });

    return const SizedBox.shrink();
  }

  Future<bool> _isReady() async {
    try {
      final body = await ref.read(apiClientProvider).getJson('/ready');
      return body is Map && body['status'] == 'ready';
    } catch (_) {
      return false;
    }
  }

  Future<void> _triggerOutboxSync(
    OfflineOutboxQueue outbox,
    int connection, {
    int retry = 0,
  }) async {
    try {
      final pending = outbox.isActive && outbox.pendingCount > 0;
      if (!pending && retry > 0) return;
      var synced = 0;
      if (pending) {
        final ready = await _isReady();
        // A late response must not publish after a disconnect or account change.
        if (!mounted || connection != _connection || !outbox.isActive) return;
        if (outbox.pendingCount == 0) return;
        if (!ready) {
          final delay = _retrySeconds[retry];
          final next = retry < _retrySeconds.length - 1 ? retry + 1 : retry;
          _retry = Timer(Duration(seconds: delay), () {
            if (mounted && connection == _connection) {
              _triggerOutboxSync(outbox, connection, retry: next);
            }
          });
          return;
        }
        synced = await outbox.flush();
        if (!mounted || !outbox.isActive) return;
      }
      if (synced > 0) {
        ref.invalidate(multiTypeFeedProvider);
        ref.invalidate(mapPinsNotifierProvider);
        ref.read(appMessengerProvider.notifier).show(
              'Back online — $synced report(s) published',
              type: ToastType.success,
            );
      } else {
        ref.read(appMessengerProvider.notifier).show(
              'Back online — synchronizing outbox queue',
              type: ToastType.info,
            );
      }
    } catch (_) {
      // Ignored or logged by queue failure handler
    }
  }
}
