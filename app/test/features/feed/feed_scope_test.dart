import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/features/compose/domain/near_duplicate_candidate.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/domain/feed_repository.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/geo/domain/device_location_service.dart';
import 'package:local_lens/features/geo/presentation/providers/geo_providers.dart';

class _RecordingFeedRepository implements FeedRepository {
  final calls = <({double? latitude, double? longitude, String? cursor})>[];
  final item = FeedItem.fromJson({
    'item_type': 'notice',
    'id': 1,
    'latitude': 12.97,
    'longitude': 77.59,
    'created_at': '2026-12-26T00:00:00Z',
  });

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
    return cursor == null ? [item] : const [];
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

  test('My Ward uses the existing fallback only when location fails', () async {
    final fix = Completer<({double lat, double lng})>();
    location.resolve = () => fix.future;
    container.read(feedScopeProvider.notifier).state = FeedScope.myWard;
    final firstPage = container.read(multiTypeFeedProvider.future);

    await Future<void>.delayed(Duration.zero);
    expect(repository.calls, isEmpty);
    fix.completeError(StateError('Location permission denied'));
    await firstPage;

    expect(repository.calls.single.latitude, defaultLatitude);
    expect(repository.calls.single.longitude, defaultLongitude);
  });
}
