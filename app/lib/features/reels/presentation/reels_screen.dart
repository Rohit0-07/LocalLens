import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/media_url.dart';
import '../../../core/utils/relative_time.dart';
import '../../../core/utils/string_formatters.dart';
import '../../feed/domain/issue.dart';
import '../../feed/presentation/like_sync.dart';
import '../../feed/presentation/media_lookahead.dart';
import '../../issue_detail/presentation/widgets/comments_section.dart';
import '../../issues/domain/flag_summary.dart';
import '../../issues/presentation/providers/flag_issue_provider.dart';
import '../../issues/presentation/widgets/flag_summary_button.dart';
import 'reels_providers.dart';

/// Instagram-Reels-style vertical, full-screen, infinitely scrolling feed of
/// issues that carry photos. Swipe up to move through each civic "reel".
class ReelsScreen extends ConsumerStatefulWidget {
  const ReelsScreen({super.key});

  @override
  ConsumerState<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends ConsumerState<ReelsScreen> {
  final PageController _pageController = PageController();
  bool _showHeader = true;
  late final _images = MediaLookahead((image) => warmImage(context, image));

  @override
  void dispose() {
    _images.clear();
    _pageController.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      final direction = notification.direction;
      if (direction == ScrollDirection.reverse && _showHeader) {
        setState(() => _showHeader = false);
      } else if (direction == ScrollDirection.forward && !_showHeader) {
        setState(() => _showHeader = true);
      }
    }
    return false;
  }

  void _lookAhead(ReelsState state) {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        ModalRoute.isCurrentOf(context) == false ||
        !identical(ref.read(reelsProvider).asData?.value, state)) {
      return;
    }
    final index = _pageController.hasClients ? _pageController.page?.round() ?? 0 : 0;
    _images.replace(reelImages(context, state.items.skip(index + 1)));
    if (state.items.length - index <= reelWindow) {
      ref.read(reelsProvider.notifier).loadMore(visibleIndex: index);
    }
  }

  Widget _more(ReelsState state) => FilledButton.tonal(
    onPressed: state.isLoadingMore ? null : () => ref.read(reelsProvider.notifier).loadMore(),
    child: Text(context.tr('feed_load_more')),
  );

  @override
  Widget build(BuildContext context) {
    final reelsAsync = ref.watch(reelsProvider);
    final active = TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) != false;
    if (!active || reelsAsync.isLoading || !reelsAsync.hasValue) _images.clear();

    return Scaffold(
      backgroundColor: Colors.black,
      body: reelsAsync.when(
        skipLoadingOnRefresh: false,
        loading: () => const Center(
          child: CircularProgressIndicator(color: AppColors.brand),
        ),
        error: (error, _) => Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.cloud_off_rounded,
                color: Colors.white54,
                size: 48,
              ),
              const SizedBox(height: 12),
              const Text(
                'Reels are unavailable right now',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () => ref.read(reelsProvider.notifier).refresh(),
                child: Text(context.tr('action_retry')),
              ),
            ],
          ),
        ),
        data: (state) {
          if (active) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _lookAhead(state));
          }
          if (state.items.isEmpty && state.hasMore) return Center(child: _more(state));
          if (state.items.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(
                    Icons.photo_library_outlined,
                    color: Colors.white54,
                    size: 48,
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'No reels yet — upload photos with an issue to see them here',
                    style: TextStyle(color: Colors.white70),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => context.push(RoutePaths.compose),
                    child: const Text('Create a Reel'),
                  ),
                ],
              ),
            );
          }

          return NotificationListener<UserScrollNotification>(
            onNotification: _handleScrollNotification,
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pageController,
                  scrollDirection: Axis.vertical,
                  itemCount: state.items.length,
                  onPageChanged: (_) {
                    WidgetsBinding.instance.addPostFrameCallback((_) => _lookAhead(state));
                  },
                  itemBuilder: (context, index) {
                    final item = state.items[index];
                    return _ReelPage(
                      issue: item.issue!,
                      thumbnailUrl: item.thumbnailUrl,
                      flagSummary: item.flagSummary,
                      more: index == state.items.length - 1 && state.hasMore ? _more(state) : null,
                    );
                  },
                ),
                // Header — hide on scroll down, show on scroll up
                Positioned(
                  top: MediaQuery.of(context).padding.top + 8,
                  left: 16,
                  right: 16,
                  child: AnimatedSlide(
                    key: const Key('reelsHeader'),
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOut,
                    offset: _showHeader ? Offset.zero : const Offset(0, -1.5),
                    child: Row(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(
                            color: AppColors.brand,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(
                            Icons.lens_rounded,
                            size: 16,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(width: 10),
                        const Text(
                          'Reels',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          key: const Key('reelsRefreshButton'),
                          icon: const Icon(
                            Icons.refresh_rounded,
                            color: Colors.white70,
                          ),
                          onPressed: () =>
                              ref.read(reelsProvider.notifier).refresh(),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// A single full-screen reel: media up top, issue details overlaid bottom.
class _ReelPage extends ConsumerWidget {
  const _ReelPage({required this.issue, required this.flagSummary, this.thumbnailUrl, this.more});

  final FlagSummary flagSummary;

  final String? thumbnailUrl;
  final Widget? more;

  final Issue issue;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final like = ref.watch(likeSyncProvider.select((likes) => likes[issue.id])) ??
        (liked: issue.hasUpvoted, count: issue.upvotesCount);
    final flags = watchFlags(ref, issue.id, flagSummary);
    final mediaUrl = issue.mediaUrls.isNotEmpty ? issue.mediaUrls.first : null;

    final cover = thumbnailUrl == null
        ? null
        : mediaImage(context, resolveMediaUrl(context, thumbnailUrl));
    return GestureDetector(
      onTap: () => context.push(RoutePaths.issueDetailFor(issue.id)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (mediaUrl != null)
            Image(
              image: reelImage(resolveMediaUrl(context, mediaUrl), context: context),
              frameBuilder: (_, child, frame, _) {
                if (frame != null || cover == null || !imageCache.containsKey(cover)) {
                  return child;
                }
                return Image(
                  image: cover,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => child,
                );
              },
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildPlaceholder(context),
            )
          else
            _buildPlaceholder(context),
          // Gradient scrim for legibility
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: const [0, 0.32, 0.82],
                colors: [
                  Colors.black.withValues(alpha: 0.15),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.90),
                ],
              ),
            ),
          ),
          if (more != null)
            Positioned(top: MediaQuery.paddingOf(context).top + 68, right: 16, child: more!),
          // Bottom info panel
          Positioned(
            left: 16,
            right: 16,
            bottom: 96,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.categorySurfaceFor(
                          issue.category,
                          isDark: true,
                        ),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        StringFormatters.humanize(issue.category).toUpperCase(),
                        style: TextStyle(
                          color: AppColors.categoryColorFor(issue.category),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${issue.ward} • ${formatRelativeTime(issue.createdAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  issue.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                  ),
                ),
                if (issue.description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    issue.description,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white70, height: 1.35),
                  ),
                ],
                if (flags.total > 0) FlagSummaryButton(summary: flags),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Icon(
                      Icons.person_outline,
                      color: Colors.white70,
                      size: 14,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        issue.reporterLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    Semantics(
                      selected: like.liked,
                      child: FilledButton.icon(
                        key: const Key('reelLike'),
                        style: _actionStyle(
                          like.liked
                              ? AppColors.brand
                              : _actionBackground,
                        ),
                        onPressed: () => ref.read(likeSyncProvider.notifier).toggle(
                          issue.id, like, context.tr('location_unavailable'),
                        ),
                        icon: Icon(
                          like.liked
                              ? Icons.thumb_up_rounded
                              : Icons.thumb_up_outlined,
                        ),
                        label: Text(context.tr('reels_like')),
                      ),
                    ),
                    FilledButton.icon(
                      key: const Key('reelComment'),
                      style: _actionStyle(_actionBackground),
                      onPressed: () => showIssueComments(context, issue),
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: Text(context.tr('action_comment')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _actionBackground = Color(0xFF20242B);

  ButtonStyle _actionStyle(Color background) => FilledButton.styleFrom(
    minimumSize: const Size(48, 48),
    backgroundColor: background,
    foregroundColor: Colors.white,
  );

  Widget _buildPlaceholder(BuildContext context) {
    return Container(
      color: const Color(0xFF14171F),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image_outlined, color: Colors.white38, size: 56),
          const SizedBox(height: 8),
          Text(
            issue.title,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ],
      ),
    );
  }
}
