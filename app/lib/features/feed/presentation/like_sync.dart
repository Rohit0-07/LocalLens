import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/feedback/app_messenger.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/connectivity.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/feed_repository.dart';
import '../domain/issue.dart';
import 'feed_providers.dart';

typedef LikeValue = ({bool liked, int count});

final likeSyncProvider =
    StateNotifierProvider<LikeSyncController, Map<int, LikeValue>>((ref) {
      ref.watch(
        sessionProvider.select(
          (session) => (session?.userId, session?.isGuest),
        ),
      );
      final controller = LikeSyncController(
        ref.watch(feedRepositoryProvider),
        ref.watch(voterLocationProvider),
        (message) => ref.read(appMessengerProvider.notifier).show(message),
      );
      ref.listen(networkStatusProvider, (_, next) {
        final status = next.asData?.value;
        if (status != null) controller.setNetworkStatus(status);
      }, fireImmediately: true);
      return controller;
    });

class _LikeIntent {
  _LikeIntent(this.confirmed, this.locationUnavailable)
    : desired = confirmed.liked;

  LikeValue confirmed;
  bool desired;
  final String locationUnavailable;
  bool inFlight = false;
  bool verifyBeforeWriting = false;
  int failures = 0;
  Timer? timer;

  LikeValue get visible => (
    liked: desired,
    count: math.max(
      0,
      confirmed.count + (desired ? 1 : 0) - (confirmed.liked ? 1 : 0),
    ),
  );
}

class LikeSyncController extends StateNotifier<Map<int, LikeValue>> {
  LikeSyncController(this._repository, this._location, this._notify)
    : super(const {});

  static const _debounce = Duration(milliseconds: 300);
  // The server uses a ten-minute sliding window for new upvotes.
  static const _rateLimitDelay = Duration(minutes: 10);
  final FeedRepository _repository;
  final VoterLocationFetcher _location;
  final void Function(String) _notify;
  final _intents = <int, _LikeIntent>{};
  Timer? _rateLimit;
  bool _offline = false;

  void toggle(int issueId, LikeValue initial, String locationUnavailable) {
    final intent = _intents.putIfAbsent(
      issueId,
      () => _LikeIntent(initial, locationUnavailable),
    );
    intent.desired = !intent.desired;
    _publish(issueId, intent);
    _schedule(issueId, intent, _debounce);
  }

  void setNetworkStatus(NetworkStatus status) {
    final wasOffline = _offline;
    _offline = status == NetworkStatus.offline;
    if (wasOffline && !_offline) _schedulePending();
  }

  void _publish(int issueId, _LikeIntent intent) {
    state = {...state, issueId: intent.visible};
  }

  void _schedulePending() {
    for (final entry in _intents.entries) {
      _schedule(entry.key, entry.value, Duration.zero);
    }
  }

  void _schedule(int issueId, _LikeIntent intent, Duration delay) {
    intent.timer?.cancel();
    if (_offline ||
        intent.inFlight ||
        (!intent.verifyBeforeWriting &&
            intent.desired == intent.confirmed.liked)) {
      return;
    }
    intent.timer = Timer(delay, () => unawaited(_sync(issueId, intent)));
  }

  Future<void> _sync(int issueId, _LikeIntent intent) async {
    if (_offline || intent.inFlight) return;
    intent.inFlight = true;
    var delay = _debounce;
    var throttled = false;
    try {
      if (intent.verifyBeforeWriting) {
        final current = await _repository.fetchIssue(issueId);
        if (!mounted) return;
        _confirm(intent, current);
        _publish(issueId, intent);
      }

      if (_offline || intent.desired == intent.confirmed.liked) return;
      if (intent.desired && _rateLimit != null) return;

      final Issue updated;
      if (intent.desired) {
        final coordinates = await _location();
        if (!mounted || _offline || !intent.desired || _rateLimit != null) {
          return;
        }
        if (coordinates == null) {
          _rollback(issueId, intent, intent.locationUnavailable);
          return;
        }
        updated = await _repository.upvoteIssue(
          issueId,
          latitude: coordinates.lat,
          longitude: coordinates.lng,
        );
      } else {
        updated = await _repository.removeUpvote(issueId);
      }
      if (!mounted) return;
      _confirm(intent, updated);
      _publish(issueId, intent);
    } catch (error) {
      if (!mounted) return;
      if (error is ApiServerException && error.statusCode == 429) {
        throttled = true;
        if (_rateLimit == null) {
          _notify(upvoteErrorMessage(error));
          _rateLimit = Timer(_rateLimitDelay, () {
            _rateLimit = null;
            _schedulePending();
          });
        }
      } else if (error is ApiNetworkException ||
          error is ApiServerException &&
              (error.statusCode >= 500 ||
                  error.code == 'already_upvoted' ||
                  error.code == 'not_upvoted')) {
        final seconds = 1 << math.min(intent.failures, 5);
        intent.failures++;
        intent.verifyBeforeWriting = true;
        delay = Duration(seconds: seconds);
      } else {
        _rollback(issueId, intent, upvoteErrorMessage(error));
      }
    } finally {
      intent.inFlight = false;
      if (mounted &&
          !throttled &&
          (_rateLimit == null ||
              !intent.desired ||
              intent.verifyBeforeWriting)) {
        _schedule(issueId, intent, delay);
      }
    }
  }

  void _confirm(_LikeIntent intent, Issue issue) {
    intent.confirmed = (liked: issue.hasUpvoted, count: issue.upvotesCount);
    intent.verifyBeforeWriting = false;
    intent.failures = 0;
  }

  void _rollback(int issueId, _LikeIntent intent, String message) {
    intent.desired = intent.confirmed.liked;
    intent.verifyBeforeWriting = false;
    intent.failures = 0;
    _publish(issueId, intent);
    _notify(message);
  }

  @override
  void dispose() {
    _rateLimit?.cancel();
    for (final intent in _intents.values) {
      intent.timer?.cancel();
    }
    super.dispose();
  }
}
