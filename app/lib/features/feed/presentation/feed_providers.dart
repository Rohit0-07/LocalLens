import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/feedback/app_messenger.dart';
import '../../../core/feedback/error_copy.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/services/location_service.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../geo/presentation/providers/geo_providers.dart';
import '../data/feed_api.dart';
import '../domain/feed_repository.dart';
import '../domain/issue.dart';

import '../domain/feed_item.dart';

const defaultLatitude = 19.1136;
const defaultLongitude = 72.8697;

/// Maps an upvote failure to a specific, actionable message so the user
/// knows *why* the vote failed (proximity / rate limit / guest) instead of
/// a generic error.
String upvoteErrorMessage(Object err) {
  final lower = err.toString().toLowerCase();
  if (err is ApiServerException) {
    final code = err.code.toLowerCase();
    if (code.contains('proximity') ||
        code.contains('too_far') ||
        lower.contains('proximity') ||
        lower.contains('too far')) {
      return 'You must be near this issue to upvote it';
    }
    if (code.contains('rate') ||
        lower.contains('rate') ||
        lower.contains('too many')) {
      return 'Too many upvotes. Please try again in a moment';
    }
    if (code.contains('guest') ||
        lower.contains('guest') ||
        lower.contains('sign in')) {
      return 'Please sign in to upvote issues';
    }
  }
  return friendlyErrorMessage(err, fallback: 'Failed to toggle upvote');
}

final feedRepositoryProvider = Provider<FeedRepository>(
  (ref) => FeedApi(ref.watch(apiClientProvider)),
);

/// Resolves the VOTER's own device location for proximity-checked actions
/// (upvotes, quorum votes). Returns null when location is unavailable or
/// permission is denied — callers must NOT fall back to the issue coordinates.
typedef VoterLocationFetcher = Future<({double lat, double lng})?> Function();

final voterLocationProvider = Provider<VoterLocationFetcher>((ref) {
  final locationService = ref.watch(locationServiceProvider);
  return () async {
    final position = await locationService.getCurrentPosition();
    if (position == null) return null;
    return (lat: position.latitude, lng: position.longitude);
  };
});

/// Spatial scope of the feed: all wards (unscoped) or the device's own ward
/// (radius query around the current location).
enum FeedScope { allWards, myWard }

final feedScopeProvider = StateProvider<FeedScope>((ref) => FeedScope.allWards);

final feedFilterProvider = StateProvider<String>((ref) => 'all');

/// Waits for the shared location lookup before paging the scoped feed.
Future<({double lat, double lng})> _feedCoords(Ref ref) async {
  try {
    return await ref.read(feedCoordinatesProvider.future);
  } catch (_) {
    return (lat: defaultLatitude, lng: defaultLongitude);
  }
}

/// Performs the upvote API call cleanly using [FeedRepository].
/// Calls [FeedRepository.removeUpvote] when [currentlyUpvoted] is true,
/// and [FeedRepository.upvoteIssue] when false.
Future<Issue> _performUpvote(
  FeedRepository repository,
  int issueId,
  double latitude,
  double longitude,
  bool currentlyUpvoted,
) async {
  if (currentlyUpvoted) {
    return repository.removeUpvote(issueId);
  } else {
    return repository.upvoteIssue(
      issueId,
      latitude: latitude,
      longitude: longitude,
    );
  }
}

final multiTypeFeedProvider = AsyncNotifierProvider<MultiTypeFeedController, List<FeedItem>>(
  MultiTypeFeedController.new,
);

class NearbyFeedLocationUnavailable implements Exception {
  const NearbyFeedLocationUnavailable([this.failure = LocationFailure.unavailable]);

  final LocationFailure failure;
}

final _nearbyFeedCoordinatesProvider =
    FutureProvider<({double lat, double lng})>((ref) async {
      try {
        return await ref.watch(deviceLocationProvider).getCurrentCoordinates();
      } on LocationFailure catch (failure) {
        throw NearbyFeedLocationUnavailable(failure);
      } catch (_) {
        throw const NearbyFeedLocationUnavailable();
      }
    });

class _FeedPages {
  _FeedPages(this.repository, this.filter);

  static const pageSize = 20;
  final FeedRepository repository;
  final String filter;
  ({double lat, double lng})? coordinates;
  bool hasMore = false;
  bool loadingMore = false;
  String? attemptedCursor;

  Future<List<FeedItem>> fetch({String? cursor}) => repository.fetchMultiTypeFeed(
    latitude: coordinates?.lat,
    longitude: coordinates?.lng,
    type: filter,
    cursor: cursor,
    limit: pageSize,
  );
}

class MultiTypeFeedController extends AsyncNotifier<List<FeedItem>> {
  _FeedPages? _pages;

  bool get canLoadMore => _pages?.hasMore ?? false;

  @override
  Future<List<FeedItem>> build() async {
    ref.watch(sessionProvider.select((session) => session?.userId));
    final pages = _FeedPages(
      ref.watch(feedRepositoryProvider),
      ref.watch(feedFilterProvider),
    );
    final scope = ref.watch(feedScopeProvider);
    _pages = pages;
    ref.onDispose(() {
      if (identical(_pages, pages)) _pages = null;
    });
    if (scope == FeedScope.myWard) {
      pages.coordinates = await ref.watch(_nearbyFeedCoordinatesProvider.future);
    }
    if (!identical(_pages, pages)) return const [];
    final items = await pages.fetch();
    pages.hasMore =
        items.length >= _FeedPages.pageSize && items.last.cursor != null;
    return items;
  }

  Future<void> refresh() async {
    if (ref.read(feedScopeProvider) == FeedScope.myWard) {
      ref.invalidate(_nearbyFeedCoordinatesProvider);
    }
    ref.invalidateSelf();
    await AsyncValue.guard(() => future);
  }

  Future<void> loadMore({bool automatic = false}) async {
    final pages = _pages;
    final current = state.asData?.value;
    if (pages == null ||
        !pages.hasMore ||
        pages.loadingMore ||
        state.isLoading ||
        current == null ||
        current.isEmpty) {
      return;
    }
    final cursor = current.last.cursor;
    if (cursor == null) return;

    // A failed background request leaves the footer available for manual retry.
    if (automatic && pages.attemptedCursor == cursor) return;
    pages.attemptedCursor = cursor;
    pages.loadingMore = true;
    try {
      final next = await pages.fetch(cursor: cursor);
      if (!identical(_pages, pages)) return;
      final latest = state.asData?.value;
      if (latest == null) return;
      final seen = {for (final item in latest) (item.itemType, item.id)};
      final additions = next
          .where((item) => seen.add((item.itemType, item.id)))
          .toList();
      pages.hasMore =
          next.length >= _FeedPages.pageSize &&
          additions.isNotEmpty &&
          additions.last.cursor != null;
      state = AsyncData([...latest, ...additions]);
    } catch (_) {
      if (!automatic && identical(_pages, pages)) rethrow;
    } finally {
      pages.loadingMore = false;
    }
  }

  Future<void> toggleUpvote(
    int issueId,
    double latitude,
    double longitude, {
    bool? currentlyUpvoted,
  }) async {
    final previousState = state;
    final currentItems = state.value;

    final index = currentItems?.indexWhere(
          (item) =>
              item.itemType == FeedItemType.issue && item.issue?.id == issueId,
        ) ??
        -1;

    final isUpvoted = (index != -1 && currentItems != null)
        ? currentItems[index].issue!.hasUpvoted
        : (currentlyUpvoted ?? false);

    if (currentItems != null && index != -1) {
      final targetIssue = currentItems[index].issue!;
      final updatedIssue = targetIssue.copyWith(
        hasUpvoted: !isUpvoted,
        upvotesCount: isUpvoted
            ? (targetIssue.upvotesCount > 0 ? targetIssue.upvotesCount - 1 : 0)
            : targetIssue.upvotesCount + 1,
      );

      final updatedList = List<FeedItem>.from(currentItems);
      updatedList[index] = currentItems[index].withIssue(updatedIssue);
      state = AsyncData(updatedList);
    }

    try {
      final repository = ref.read(feedRepositoryProvider);
      final responseIssue = await _performUpvote(
        repository,
        issueId,
        latitude,
        longitude,
        isUpvoted,
      );

      final latestItems = state.value;
      if (latestItems != null) {
        final latestIndex = latestItems.indexWhere(
          (i) => i.itemType == FeedItemType.issue && i.issue?.id == issueId,
        );
        if (latestIndex != -1) {
          final refreshedList = List<FeedItem>.from(latestItems);
          refreshedList[latestIndex] = latestItems[latestIndex].withIssue(responseIssue);
          state = AsyncData(refreshedList);
        }
      }
    } catch (err) {
      state = previousState;
      ref.read(appMessengerProvider.notifier).show(upvoteErrorMessage(err));
      rethrow;
    }
  }
}

final feedProvider = AsyncNotifierProvider<FeedController, List<Issue>>(
  FeedController.new,
);

class FeedController extends AsyncNotifier<List<Issue>> {
  @override
  Future<List<Issue>> build() async {
    final repository = ref.watch(feedRepositoryProvider);
    final coords = await _feedCoords(ref);
    return repository.fetchNearby(
      latitude: coords.lat,
      longitude: coords.lng,
    );
  }

  Future<void> refresh() async {
    ref.invalidate(feedCoordinatesProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(build);
  }
}
