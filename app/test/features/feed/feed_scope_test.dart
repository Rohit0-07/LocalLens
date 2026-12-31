import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/services/location_service.dart';
import 'package:local_lens/features/compose/domain/near_duplicate_candidate.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/domain/feed_repository.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/feed/presentation/feed_screen.dart';
import 'package:local_lens/features/geo/domain/device_location_service.dart';
import 'package:local_lens/features/geo/presentation/providers/geo_providers.dart';

class _RecordingFeedRepository implements FeedRepository {
  final calls = <({double? latitude, double? longitude, String? cursor})>[];
  final filters = <String>[];
  Future<List<FeedItem>> Function()? fetchNextPage;

  static FeedItem notice(int id) => FeedItem.fromJson({
    'item_type': 'notice',
    'id': id,
    'title': 'Notice $id',
    'latitude': 12.97,
    'longitude': 77.59,
    'created_at': '2026-12-26T00:00:00Z',
  });

  FeedItem get item => notice(1);

  @override
  Future<List<FeedItem>> fetchMultiTypeFeed({
    double? latitude,
    double? longitude,
    double radiusKm = 5.0,
    String type = 'all',
    String? cursor,
    int limit = 20,
  }) async {
    calls.add((latitude: latitude, longitude: longitude, cursor: cursor));
    filters.add(type);
    if (cursor == null) {
      return List.generate(limit, (index) => notice(limit - index));
    }
    return fetchNextPage == null ? const [] : await fetchNextPage!();
  }

  @override
  Future<List<Issue>> fetchNearby({
    required double latitude,
    required double longitude,
    double radiusKm = 5.0,
  }) async =>
      [];

  @override
  Future<Issue> fetchIssue(int issueId) => throw UnimplementedError();

  @override
  Future<Issue> createIssue({
    required String title,
    required String description,
    required String category,
    required double latitude,
    required double longitude,
    required bool isAnonymous,
    bool isFuzzed = false,
    bool isShielded = false,
    String? clientDraftId,
    List<String> mediaUrls = const [],
  }) =>
      throw UnimplementedError();

  @override
  Future<List<NearDuplicateCandidate>> checkNearDuplicates({
    required double latitude,
    required double longitude,
    String? category,
    double radiusKm = 0.030,
  }) async =>
      [];

  @override
  Future<Issue> submitResolution({
    required int issueId,
    required String proofUrl,
    String? notes,
  }) =>
      throw UnimplementedError();

  @override
  Future<Issue> voteQuorum({
    required int issueId,
    required String vote,
    required double latitude,
    required double longitude,
    String? reason,
  }) =>
      throw UnimplementedError();

  @override
  Future<Issue> upvoteIssue(
    int issueId, {
    required double latitude,
    required double longitude,
  }) =>
      throw UnimplementedError();

  @override
  Future<Issue> removeUpvote(int issueId) => throw UnimplementedError();

  @override
  Future<Issue> toggleUpvote(
    int issueId, {
    required double latitude,
    required double longitude,
    required bool currentlyUpvoted,
  }) =>
      throw UnimplementedError();

  @override
  Future<List<Issue>> fetchUserIssues({int? userId, String? status}) async => [];

  @override
  Future<Map<String, dynamic>> fetchPublicUserProfile(int userId) async => {};

  @override
  Future<void> deleteIssue(int issueId) async {}
}

class _RecordingDeviceLocation implements DeviceLocationService {
  int calls = 0;
  Future<({double lat, double lng})> Function() resolve =
      () async => (lat: 12.97, lng: 77.59);

  @override
  Future<({double lat, double lng})> getCurrentCoordinates() {
    calls++;
    return resolve();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _RecordingFeedRepository repository;
  late _RecordingDeviceLocation location;
  late ProviderContainer container;

  setUp(() {
    repository = _RecordingFeedRepository();
    location = _RecordingDeviceLocation();
    container = ProviderContainer(
      overrides: [
        feedRepositoryProvider.overrideWithValue(repository),
        deviceLocationProvider.overrideWithValue(location),
      ],
    );
    addTearDown(container.dispose);
  });

  test('default scope is all wards: feed fetched without coordinates',
      () async {
    await container.read(multiTypeFeedProvider.future);

    expect(container.read(feedScopeProvider), FeedScope.allWards);
    expect(repository.calls, hasLength(1));
    expect(repository.calls.single.latitude, isNull);
    expect(repository.calls.single.longitude, isNull);

    await container.read(multiTypeFeedProvider.notifier).refresh();

    expect(repository.calls, hasLength(2));
    expect(repository.calls.last.latitude, isNull);
    expect(repository.calls.last.longitude, isNull);
    expect(location.calls, 0);
  });

  test('switching to my ward refetches scoped to device coordinates', () async {
    await container.read(multiTypeFeedProvider.future);

    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    await container.read(multiTypeFeedProvider.future);

    expect(repository.calls, hasLength(2));
    expect(repository.calls.last.latitude, 12.97);
    expect(repository.calls.last.longitude, 77.59);
  });

  test('switching back to all wards drops the coordinates again', () async {
    await container.read(multiTypeFeedProvider.future);
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    await container.read(multiTypeFeedProvider.future);
    container.read(feedScopeProvider.notifier).state = FeedScope.allWards;
    await container.read(multiTypeFeedProvider.future);

    expect(repository.calls, hasLength(3));
    expect(repository.calls.last.latitude, isNull);
    expect(repository.calls.last.longitude, isNull);
  });

  test('paging still uses the coordinates which produced its cursor', () async {
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    await container.read(multiTypeFeedProvider.future);

    location.resolve = () async => (lat: 13.08, lng: 80.27);
    container.invalidate(feedCoordinatesProvider);
    await container.read(feedCoordinatesProvider.future);
    await container.read(multiTypeFeedProvider.notifier).loadMore();

    expect(repository.calls.last.latitude, 12.97);
    expect(repository.calls.last.longitude, 77.59);
    expect(repository.calls.last.cursor, repository.item.cursor);
  });

  test('My Ward waits for GPS on entry and refresh and reuses it for paging',
      () async {
    final firstFix = Completer<({double lat, double lng})>();
    location.resolve = () => firstFix.future;
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    final firstPage = container.read(multiTypeFeedProvider.future);

    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, isEmpty);
    firstFix.complete((lat: 12.97, lng: 77.59));
    await firstPage;

    final feed = container.read(multiTypeFeedProvider.notifier);
    await feed.loadMore();
    expect(repository.calls, [
      (latitude: 12.97, longitude: 77.59, cursor: null),
      (latitude: 12.97, longitude: 77.59, cursor: repository.item.cursor),
    ]);
    expect(location.calls, 1);

    final nextFix = Completer<({double lat, double lng})>();
    location.resolve = () => nextFix.future;
    final refresh = feed.refresh();
    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, hasLength(2));
    final paginationDuringRefresh = feed.loadMore();
    nextFix.complete((lat: 13.08, lng: 80.27));
    await refresh;
    await paginationDuringRefresh;

    await feed.loadMore();
    expect(repository.calls.skip(2), [
      (latitude: 13.08, longitude: 80.27, cursor: null),
      (latitude: 13.08, longitude: 80.27, cursor: repository.item.cursor),
    ]);
    expect(location.calls, 2);
  });

  test('Nearby Wards waits for a real location and can retry a failed fix', () async {
    final fix = Completer<({double lat, double lng})>();
    location.resolve = () => fix.future;
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    final firstPage = container.read(multiTypeFeedProvider.future);

    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, isEmpty);
    final unavailable = expectLater(firstPage, throwsA(isA<NearbyFeedLocationUnavailable>()));
    fix.completeError(StateError('Location permission denied'));
    await unavailable;
    expect(repository.calls, isEmpty);

    location.resolve = () async => (lat: 13.08, lng: 80.27);
    await container.read(multiTypeFeedProvider.notifier).refresh();
    expect(repository.calls.single.latitude, 13.08);
    expect(repository.calls.single.longitude, 80.27);
  });

  test('an in-flight page is requested once and discarded on a scope change', () async {
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    container.read(feedFilterProvider.notifier).state = 'notice';
    await container.read(multiTypeFeedProvider.future);
    final next = Completer<List<FeedItem>>();
    repository.fetchNextPage = () => next.future;

    final feed = container.read(multiTypeFeedProvider.notifier);
    final oldPage = feed.loadMore();
    await feed.loadMore();
    expect(repository.calls, hasLength(2));
    expect(repository.filters, ['notice', 'notice']);

    container.read(feedScopeProvider.notifier).state = FeedScope.allWards;
    await container.read(multiTypeFeedProvider.future);
    next.complete([_RecordingFeedRepository.notice(100)]);
    await oldPage;

    expect(repository.calls.last.latitude, isNull);
    expect(repository.calls.last.cursor, isNull);
    expect(container.read(multiTypeFeedProvider).value!.map((item) => item.id), isNot(contains(100)));
  });

  testWidgets('Nearby prompts to turn on services only for a disabled service', (tester) async {
    final expected = {
      LocationFailure.servicesDisabled: 'Turn on location services and try again.',
      LocationFailure.permissionDenied: 'Allow location access for LocalLens in device settings.',
      LocationFailure.unavailable: "Couldn't get your location. Try again.",
    };
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    location.resolve = () async => throw LocationFailure.servicesDisabled;
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: FeedScreen()),
    ));
    await tester.pumpAndSettle();
    for (final entry in expected.entries) {
      location.resolve = () async => throw entry.key;
      await container.read(multiTypeFeedProvider.notifier).refresh();
      await tester.pumpAndSettle();
      expect(find.text(entry.value), findsOneWidget);
      if (entry.key != LocationFailure.servicesDisabled) {
        expect(find.text(expected[LocationFailure.servicesDisabled]!), findsNothing);
      }
    }
    expect(repository.calls, isEmpty);
  });

  testWidgets('Home prefetches once in Nearby Wards and keeps manual retry', (tester) async {
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    container.read(feedFilterProvider.notifier).state = 'notice';
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: FeedScreen()),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Nearby wards'), findsOneWidget);
    expect(repository.calls.single.latitude, 12.97);

    location.resolve = () async => (lat: 13.08, lng: 80.27);
    await tester.fling(find.byKey(const Key('homeFeedScroll')), const Offset(0, 340), 1000);
    await tester.pumpAndSettle();
    expect(repository.calls, hasLength(2));
    expect(repository.calls.last.latitude, 13.08);
    expect(repository.calls.last.cursor, isNull);

    repository.fetchNextPage = () async => throw Exception('offline');
    final loadMore = find.byKey(const Key('feedLoadMore'));
    await tester.scrollUntilVisible(
      loadMore,
      450,
      scrollable: find.descendant(
        of: find.byKey(const Key('homeFeedScroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(loadMore);
    await tester.pumpAndSettle();
    expect(loadMore.hitTestable(), findsOneWidget);
    expect(repository.calls, hasLength(3));
    expect(repository.calls.last.cursor, repository.item.cursor);
    repository.fetchNextPage = null;
    await tester.tap(loadMore);
    await tester.pumpAndSettle();
    expect(repository.calls.last.latitude, 13.08);
    expect(repository.calls.last.cursor, repository.item.cursor);
    expect(repository.filters, ['notice', 'notice', 'notice', 'notice']);
    expect(find.byKey(const Key('endOfFeedState')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
