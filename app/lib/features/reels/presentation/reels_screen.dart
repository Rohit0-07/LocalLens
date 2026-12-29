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
import '../../feed/presentation/feed_providers.dart';
import '../../issue_detail/presentation/widgets/comments_section.dart';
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
  final _pendingLikes = <int>{};

  Future<void> _toggleLike(Issue issue) async {
    if (_pendingLikes.contains(issue.id)) return;
    setState(() => _pendingLikes.add(issue.id));
    try {
      final coords = await ref.read(voterLocationProvider)();
      if (!mounted) return;
      if (coords == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.tr('location_unavailable'))),
        );
        return;
      }
      await ref
          .read(reelsProvider.notifier)
          .toggleUpvote(issue, coords.lat, coords.lng);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(upvoteErrorMessage(error))));
      }
    } finally {
      if (mounted) setState(() => _pendingLikes.remove(issue.id));
    }
  }

  @override
  void dispose() {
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

  void _maybeLoadMore(int index, ReelsState state) {
    if (index >= state.items.length - 2) {
      ref.read(reelsProvider.notifier).loadMore();
    }
  }

  @override
  Widget build(BuildContext context) {
    final reelsAsync = ref.watch(reelsProvider);

    return Scaffold(
      backgroundColor: Colors.black,
      body: reelsAsync.when(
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
                  onPageChanged: (index) => _maybeLoadMore(index, state),
                  itemBuilder: (context, index) {
                    final issue = state.items[index].issue!;
                    return _ReelPage(
                      issue: issue,
                      onLike: _pendingLikes.contains(issue.id)
                          ? null
                          : () => _toggleLike(issue),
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
class _ReelPage extends StatelessWidget {
  const _ReelPage({required this.issue, required this.onLike});

  final Issue issue;
  final VoidCallback? onLike;

  @override
  Widget build(BuildContext context) {
    final mediaUrl = issue.mediaUrls.isNotEmpty ? issue.mediaUrls.first : null;

    return GestureDetector(
      onTap: () => context.push(RoutePaths.issueDetailFor(issue.id)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (mediaUrl != null)
            Image.network(
              resolveMediaUrl(context, mediaUrl),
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
                colors: [
                  Colors.black.withValues(alpha: 0.15),
                  Colors.transparent,
                  Colors.black.withValues(alpha: 0.75),
                ],
              ),
            ),
          ),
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
                      selected: issue.hasUpvoted,
                      child: FilledButton.icon(
                        key: const Key('reelLike'),
                        style: _actionStyle(
                          issue.hasUpvoted
                              ? AppColors.brand
                              : _actionBackground,
                        ),
                        onPressed: onLike,
                        icon: Icon(
                          issue.hasUpvoted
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
