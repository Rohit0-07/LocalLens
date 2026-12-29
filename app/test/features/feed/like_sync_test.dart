import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/network/api_exceptions.dart';
import 'package:local_lens/core/network/connectivity.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/like_sync.dart';

import '../../helpers.dart';

class _VoteRepository extends FakeFeedRepository {
  Issue current = buildIssue(
    id: 1,
  ).copyWith(hasUpvoted: false, upvotesCount: 7);
  final writes = <bool>[];
  Object? nextError;
  Completer<void>? holdWrite;
  bool loseResponse = false;
  int reads = 0;

  @override
  Future<Issue> fetchIssue(int issueId) async {
    reads++;
    return current;
  }

  @override
  Future<Issue> upvoteIssue(
    int issueId, {
    required double latitude,
    required double longitude,
  }) => _write(true);

  @override
  Future<Issue> removeUpvote(int issueId) => _write(false);

  Future<Issue> _write(bool liked) async {
    writes.add(liked);
    await holdWrite?.future;
    if (nextError case final error?) {
      nextError = null;
      throw error;
    }
    current = current.copyWith(hasUpvoted: liked, upvotesCount: liked ? 8 : 7);
    if (loseResponse) {
      loseResponse = false;
      throw ApiNetworkException('Connection timed out');
    }
    return current;
  }
}

void main() {
  late _VoteRepository repository;
  late LikeSyncController controller;
  late Map<int, LikeValue> visibleLikes;

  setUp(() {
    repository = _VoteRepository();
    controller = LikeSyncController(
      repository,
      () async => (lat: 19.1, lng: 72.8),
      (_) {},
    );
    controller.addListener((value) => visibleLikes = value);
  });
  tearDown(() => controller.dispose());

  void tap() =>
      controller.toggle(1, (liked: false, count: 7), 'Location unavailable');

  testWidgets('coalesces a burst and follows a newer tap during a write', (
    tester,
  ) async {
    tap();
    tap();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.writes, isEmpty);

    repository.holdWrite = Completer<void>();
    tap();
    tap();
    tap();
    expect(visibleLikes[1], (liked: true, count: 8));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.writes, [true]);

    tap();
    expect(visibleLikes[1], (liked: false, count: 7));
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.writes, [true]);

    repository.holdWrite!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(repository.writes, [true, false]);
    expect(repository.current.hasUpvoted, isFalse);
    expect(visibleLikes[1], (liked: false, count: 7));
  });

  testWidgets(
    'reconnect verifies a lost response before applying a newer choice',
    (tester) async {
      repository.loseResponse = true;
      tap();
      await tester.pump(const Duration(milliseconds: 300));
      controller.setNetworkStatus(NetworkStatus.offline);
      tap();
      await tester.pump(const Duration(seconds: 3));
      expect(repository.writes, [true]);
      expect(repository.reads, 0);

      controller.setNetworkStatus(NetworkStatus.online);
      await tester.pump(const Duration(milliseconds: 1));
      expect(repository.reads, 1);
      expect(repository.writes, [true, false]);
      expect(repository.current.upvotesCount, 7);
      expect(visibleLikes[1], (liked: false, count: 7));
    },
  );

  testWidgets(
    'waits out the server rate limit without dropping the latest choice',
    (tester) async {
      repository.nextError = ApiServerException(
        statusCode: 429,
        code: 'rate_limited',
        message: 'Rate limit exceeded',
      );
      tap();
      await tester.pump(const Duration(milliseconds: 300));
      expect(repository.writes, [true]);
      expect(visibleLikes[1], (liked: true, count: 8));

      await tester.pump(const Duration(minutes: 9));
      expect(repository.writes, [true]);
      await tester.pump(const Duration(minutes: 1));
      expect(repository.writes, [true, true]);
      expect(repository.current.hasUpvoted, isTrue);
      expect(visibleLikes[1], (liked: true, count: 8));
    },
  );
}
