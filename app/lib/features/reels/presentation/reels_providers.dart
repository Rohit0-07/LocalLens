import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../../feed/domain/feed_item.dart';
import '../../feed/domain/feed_repository.dart';
import '../../feed/presentation/feed_providers.dart';
import '../../geo/presentation/providers/geo_providers.dart';

/// A paginated, cursor-driven list of issues with media for the Reels-style
/// vertical infinite feed. Only issues that actually have attached media are
/// surfaced, so every reel is visually driven.
class ReelsState {
  final List<FeedItem> items;
  final String? cursor;
  final bool hasMore;
  final bool isLoadingMore;

  const ReelsState({
    this.items = const [],
    this.cursor,
    this.hasMore = true,
    this.isLoadingMore = false,
  });

  ReelsState copyWith({
    List<FeedItem>? items,
    String? cursor,
    bool? hasMore,
    bool? isLoadingMore,
  }) {
    return ReelsState(
      items: items ?? this.items,
      cursor: cursor ?? this.cursor,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

final reelsProvider = AsyncNotifierProvider<ReelsController, ReelsState>(
  ReelsController.new,
);

class ReelsController extends AsyncNotifier<ReelsState> {
  late FeedRepository _repo;
  late ({double lat, double lng}) _coordinates;
  int _generation = 0;
  int? _lastPrefetch;

  @override
  Future<ReelsState> build() async {
    ref.watch(sessionProvider.select((session) => session?.userId));
    final generation = ++_generation;
    ref.onDispose(() => _generation++);
    _lastPrefetch = null;
    _repo = ref.watch(feedRepositoryProvider);
    final coords = await ref.read(feedCoordinatesProvider.future);
    if (_generation != generation) return const ReelsState();
    _coordinates = coords;
    return _fetchPage();
  }

  Future<ReelsState> _fetchPage({String? cursor}) async {
    const pageSize = 10;
    final items = await _repo.fetchMultiTypeFeed(
      latitude: _coordinates.lat,
      longitude: _coordinates.lng,
      type: 'issue',
      cursor: cursor,
      limit: pageSize,
    );
    // The cursor belongs to the raw page, even when the tail has no photos.
    final nextCursor = items.lastOrNull?.cursor;
    final advanced = nextCursor != null && nextCursor != cursor;
    return ReelsState(
      items: advanced
          ? items.where((i) => i.issue?.mediaUrls.isNotEmpty ?? false).toList()
          : const [],
      cursor: advanced ? nextCursor : cursor,
      hasMore: advanced && items.length == pageSize,
    );
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await AsyncValue.guard(() => future);
  }

  Future<void> loadMore({int? visibleIndex}) async {
    final current = state.asData?.value;
    if (state.isLoading ||
        current == null ||
        !current.hasMore ||
        current.isLoadingMore) {
      return;
    }
    // Sparse pages must not cause an unbounded chain of background reads.
    if (visibleIndex != null && _lastPrefetch == visibleIndex) return;
    if (visibleIndex != null) _lastPrefetch = visibleIndex;
    final generation = _generation;
    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final next = await _fetchPage(cursor: current.cursor);
      if (generation != _generation) return;
      final seen = current.items.map((item) => item.id).toSet();
      state = AsyncData(
        next.copyWith(
          items: [
            ...current.items,
            ...next.items.where((item) => seen.add(item.id)),
          ],
        ),
      );
    } catch (_) {
      if (generation == _generation) state = AsyncData(current);
    }
  }
}
