import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../geo/presentation/providers/geo_providers.dart';
import '../../geo/presentation/widgets/ward_location_chip.dart';
import '../../compose/presentation/compose_providers.dart';
import '../../notifications/presentation/controllers/notifications_controller.dart';
import '../domain/feed_item.dart';
import 'feed_providers.dart';
import 'media_lookahead.dart';
import 'widgets/feed_empty_state.dart';
import 'widgets/feed_skeleton_list.dart';
import 'widgets/issue_card.dart';
import 'widgets/local_talk_card.dart';
import 'widgets/notice_card.dart';
import 'widgets/win_card.dart';

class FeedScreen extends ConsumerStatefulWidget {
  const FeedScreen({super.key});

  @override
  ConsumerState<FeedScreen> createState() => _FeedScreenState();
}

class _FeedScreenState extends ConsumerState<FeedScreen> {
  late final _images = MediaLookahead((image) => warmImage(context, image));

  @override
  void dispose() {
    _images.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final feedAsync = ref.watch(multiTypeFeedProvider);
    final feed = ref.read(multiTypeFeedProvider.notifier);
    final active = TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!active || feedAsync.isLoading || !feedAsync.hasValue) _images.clear();
    final selectedFilter = ref.watch(feedFilterProvider);
    final selectedScope = ref.watch(feedScopeProvider);
    final pendingOutboxCount = ref.watch(offlineOutboxProvider).pendingCount;
    final unreadNotificationCount = ref.watch(unreadNotificationCountProvider);

    final header = Material(
      key: const Key('feedHeader'),
      color: theme.scaffoldBackgroundColor,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Title + actions row
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 4, 0),
            child: Row(
              children: [
                Flexible(
                  flex: 3,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: InkWell(
                      key: const Key('feedTitleTap'),
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        ref.read(multiTypeFeedProvider.notifier).refresh();
                      },
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Image.asset(
                            'assets/branding/launcher-icon.png',
                            width: 40,
                            height: 40,
                            cacheWidth:
                                (40 * MediaQuery.devicePixelRatioOf(context))
                                    .round(),
                            excludeFromSemantics: true,
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: AlignmentDirectional.centerStart,
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    const TextSpan(text: 'Local'),
                                    TextSpan(
                                      text: 'Lens',
                                      style: TextStyle(
                                        color: isDark
                                            ? AppColors.brandDarkMode
                                            : AppColors.brand,
                                      ),
                                    ),
                                  ],
                                ),
                                semanticsLabel: context.tr('feed_title'),
                                style: theme.textTheme.titleLarge?.copyWith(
                                  color: isDark
                                      ? theme.colorScheme.onSurface
                                      : AppColors.brandDeep,
                                  fontSize: 21,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: WardLocationChip(
                    key: const Key('feedAreaLabel'),
                    state: ref.watch(wardLocationProvider),
                    compact: true,
                  ),
                ),
                if (pendingOutboxCount > 0)
                  IconButton(
                    key: const Key('feedOutboxButton'),
                    tooltip: context.tr('outbox_title'),
                    icon: Badge(
                      label: Text('$pendingOutboxCount'),
                      backgroundColor: AppColors.brand,
                      child: const Icon(Icons.cloud_upload_outlined),
                    ),
                    onPressed: () => context.push(RoutePaths.outbox),
                  ),
                IconButton(
                  tooltip: context.tr('action_search'),
                  icon: const Icon(Icons.search),
                  onPressed: () => context.push(RoutePaths.search),
                ),
                IconButton(
                  key: const Key('feedNotificationButton'),
                  tooltip: context.tr('notifications_title'),
                  icon: Badge(
                    isLabelVisible: unreadNotificationCount > 0,
                    label: Text('$unreadNotificationCount'),
                    backgroundColor: AppColors.brand,
                    child: const Icon(Icons.notifications_outlined),
                  ),
                  onPressed: () => context.push(RoutePaths.notifications),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                _buildScopeChip(
                  context,
                  ref,
                  FeedScope.allWards,
                  context.tr('feed_scope_all'),
                  selectedScope,
                  const Key('feedScopeChip_all'),
                ),
                const SizedBox(width: 8),
                _buildScopeChip(
                  context,
                  ref,
                  FeedScope.myWard,
                  context.tr('feed_scope_my_ward'),
                  selectedScope,
                  const Key('feedScopeChip_my_ward'),
                ),
                SizedBox(
                  height: 20,
                  child: VerticalDivider(width: 20, color: theme.dividerColor),
                ),
                _buildFilterChip(
                  context,
                  ref,
                  'all',
                  context.tr('feed_filter_all'),
                  selectedFilter,
                  const Key('feedFilterChip_all'),
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  ref,
                  'issue',
                  context.tr('feed_filter_issues'),
                  selectedFilter,
                  const Key('feedFilterChip_issues'),
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  ref,
                  'win',
                  context.tr('feed_filter_wins'),
                  selectedFilter,
                  const Key('feedFilterChip_wins'),
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  ref,
                  'notice',
                  context.tr('feed_filter_notices'),
                  selectedFilter,
                  const Key('feedFilterChip_notices'),
                ),
                const SizedBox(width: 8),
                _buildFilterChip(
                  context,
                  ref,
                  'local_talk',
                  context.tr('feed_filter_talk'),
                  selectedFilter,
                  const Key('feedFilterChip_local_talk'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: theme.colorScheme.outlineVariant),
        ],
      ),
    );

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: AppColors.brand,
          onRefresh: () => ref.read(multiTypeFeedProvider.notifier).refresh(),
          child: CustomScrollView(
            key: const Key('homeFeedScroll'),
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverFloatingHeader(
                animationStyle: const AnimationStyle(
                  duration: Duration(milliseconds: 180),
                  reverseDuration: Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  reverseCurve: Curves.easeOutCubic,
                ),
                child: header,
              ),
              feedAsync.when(
                loading: () => const SliverFillRemaining(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: FeedSkeletonList(
                      key: Key('feedSkeleton'),
                      itemCount: 4,
                    ),
                  ),
                ),
                error: (error, _) => SliverFillRemaining(
                  hasScrollBody: false,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: FeedEmptyState(
                      icon: error is NearbyFeedLocationUnavailable
                          ? Icons.location_off_outlined
                          : Icons.cloud_off_outlined,
                      title: 'Unavailable',
                      message: error is NearbyFeedLocationUnavailable
                          ? context.tr(error.failure.messageKey)
                          : 'Feed unavailable',
                      actionLabel: 'Retry',
                      onAction: () =>
                          ref.read(multiTypeFeedProvider.notifier).refresh(),
                    ),
                  ),
                ),
                data: (items) => items.isEmpty
                    ? SliverFillRemaining(
                        hasScrollBody: false,
                        child: FeedEmptyState(
                          key: const Key('feedEmptyState'),
                          icon: Icons.check_circle_outline,
                          title: context.tr('feed_empty_title'),
                          message: context.tr('feed_empty_msg'),
                        ),
                      )
                    : SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                        sliver: SliverList(
                          delegate: _FeedDelegate(
                            count: items.length + 1,
                            onLayout: (last) {
                              if (!mounted || !active || feedAsync.isLoading ||
                                  !identical(ref.read(multiTypeFeedProvider), feedAsync)) {
                                return;
                              }
                              _images.replace(feedImages(context, items.skip(last + 1)));
                              if (items.length - last <= 4) {
                                feed.loadMore(automatic: true);
                              }
                            },
                            itemBuilder: (context, index) {
                              if (index == items.length) {
                                if (feedAsync.isLoading) return const SizedBox.shrink();
                                return feed.canLoadMore
                                    ? _FeedLoadMore(
                                        key: ValueKey(items.last.cursor),
                                        onLoad: feed.loadMore,
                                      )
                                    : _buildEndOfFeedWidget(context);
                              }
                              final item = items[index];
                              switch (item.itemType) {
                                case FeedItemType.win:
                                  if (item.win != null) {
                                    return WinCard(win: item.win!);
                                  }
                                  break;
                                case FeedItemType.notice:
                                  if (item.notice != null) {
                                    return NoticeCard(notice: item.notice!);
                                  }
                                  break;
                                case FeedItemType.localTalk:
                                  if (item.localTalk != null) {
                                    return LocalTalkCard(post: item.localTalk!);
                                  }
                                  break;
                                case FeedItemType.issue:
                                  if (item.issue != null) {
                                    return IssueCard(issue: item.issue!);
                                  }
                                  break;
                              }
                              return const SizedBox.shrink();
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(
    BuildContext context,
    WidgetRef ref,
    String value,
    String label,
    String currentFilter,
    Key key,
  ) {
    final isSelected = currentFilter == value;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return FilterChip(
      key: key,
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      selectedColor: theme.colorScheme.primaryContainer,
      backgroundColor: isDark
          ? theme.colorScheme.surfaceContainerHigh
          : theme.colorScheme.surface,
      side: BorderSide(
        color: isSelected
            ? theme.colorScheme.primary
            : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
        width: isSelected ? 1.4 : 1,
      ),
      labelStyle: TextStyle(
        color: isSelected
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
        fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
        fontSize: 13,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onSelected: (_) {
        ref.read(feedFilterProvider.notifier).state = value;
      },
    );
  }

  Widget _buildScopeChip(
    BuildContext context,
    WidgetRef ref,
    FeedScope value,
    String label,
    FeedScope currentScope,
    Key key,
  ) {
    final isSelected = currentScope == value;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return FilterChip(
      key: key,
      avatar: Icon(
        value == FeedScope.allWards
            ? Icons.public_outlined
            : Icons.location_on_outlined,
        size: 15,
        color: isSelected
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
      ),
      label: Text(label),
      selected: isSelected,
      showCheckmark: false,
      selectedColor: theme.colorScheme.primaryContainer,
      backgroundColor: isDark
          ? theme.colorScheme.surfaceContainerHigh
          : theme.colorScheme.surface,
      side: BorderSide(
        color: isSelected
            ? theme.colorScheme.primary
            : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
        width: isSelected ? 1.4 : 1,
      ),
      labelStyle: TextStyle(
        color: isSelected
            ? theme.colorScheme.onPrimaryContainer
            : theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w700,
        fontSize: 13,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      onSelected: (_) {
        ref.read(feedScopeProvider.notifier).state = value;
      },
    );
  }

  Widget _buildEndOfFeedWidget(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      key: const Key('endOfFeedState'),
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isDark
                  ? theme.colorScheme.primary.withValues(alpha: 0.2)
                  : theme.colorScheme.primaryContainer,
              border: Border.all(
                color: theme.colorScheme.primary.withValues(alpha: 0.3),
                width: 1,
              ),
            ),
            child: Icon(
              Icons.check_rounded,
              color: theme.colorScheme.primary,
              size: 24,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            context.tr('feed_end_of_feed'),
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: theme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.tr('feed_end_of_feed_msg'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _FeedLoadMore extends StatefulWidget {
  const _FeedLoadMore({super.key, required this.onLoad});

  final Future<void> Function() onLoad;

  @override
  State<_FeedLoadMore> createState() => _FeedLoadMoreState();
}

class _FeedLoadMoreState extends State<_FeedLoadMore> {
  bool _loading = false;
  bool _failed = false;

  Future<void> _load() async {
    setState(() => _loading = true);
    var failed = false;
    try {
      await widget.onLoad();
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = failed;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Center(
      child: OutlinedButton(
        key: const Key('feedLoadMore'),
        onPressed: _loading ? null : _load,
        child: _loading
            ? const SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(context.tr(_failed ? 'action_retry' : 'feed_load_more')),
      ),
    );
  }
}

/// Ask the sliver for the end of its actual layout range, including Flutter's
/// cache extent. Card heights vary, so a pixel threshold would miss short cards.
class _FeedDelegate extends SliverChildBuilderDelegate {
  _FeedDelegate({
    required int count,
    required IndexedWidgetBuilder itemBuilder,
    required this.onLayout,
  }) : super(
          (context, index) => Padding(
            padding: EdgeInsets.only(top: index == 0 ? 0 : 16),
            child: itemBuilder(context, index),
          ),
          childCount: count,
        );

  final ValueChanged<int> onLayout;
  int? _last;

  @override
  void didFinishLayout(int firstIndex, int lastIndex) {
    if (_last == lastIndex) return;
    _last = lastIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_last == lastIndex) onLayout(lastIndex);
    });
  }
}
