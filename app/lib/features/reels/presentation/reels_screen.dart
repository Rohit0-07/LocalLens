import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/l10n/app_strings.dart';
import '../../../core/router/route_paths.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/media_url.dart';
import '../../../core/utils/profile_navigation.dart';
import '../../../core/utils/relative_time.dart';
import '../../../core/utils/string_formatters.dart';
import '../../../shared/widgets/media_preview_widget.dart';
import '../../feed/domain/issue.dart';
import '../../feed/presentation/feed_providers.dart';
import '../../issue_detail/presentation/widgets/comments_sheet.dart';
import '../presentation/reels_providers.dart';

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
              const Icon(Icons.cloud_off_rounded,
                  color: Colors.white54, size: 48),
              const SizedBox(height: 12),
              const Text(
                'Reels are unavailable right now',
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 12),
              FilledButton.tonal(
                onPressed: () =>
                    ref.read(reelsProvider.notifier).refresh(),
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
                  const Icon(Icons.photo_library_outlined,
                      color: Colors.white54, size: 48),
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
                    return _ReelPage(issue: issue, index: index);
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
                          icon: const Icon(Icons.refresh_rounded,
                              color: Colors.white70),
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

/// A sleek, modern full-screen reel: video/media takes center stage without
/// heavy scrim; compact info at bottom left, vertical right-rail action buttons
/// (like, comments, share, play video).
class _ReelPage extends ConsumerWidget {
  const _ReelPage({required this.issue, required this.index});

  final Issue issue;
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rawUrl = issue.mediaUrls.isNotEmpty
        ? issue.mediaUrls.first
        : issue.videoUrl;
    final isVideo = (issue.videoUrl != null && issue.videoUrl!.isNotEmpty) ||
        (rawUrl != null && MediaItem.isVideoUrl(rawUrl));
    final resolvedVideoUrl = issue.videoUrl ?? (isVideo ? rawUrl : null);

    return GestureDetector(
      onTap: () => context.push(RoutePaths.issueDetailFor(issue.id)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Media Viewport (Unobscured)
          if (rawUrl != null)
            Image.network(
              resolveMediaUrl(rawUrl),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => _buildPlaceholder(context),
            )
          else
            _buildPlaceholder(context),

          // 2. Play Badge Overlay in center if video
          if (isVideo && resolvedVideoUrl != null)
            Center(
              child: GestureDetector(
                key: Key('reelPlayCenterButton_${issue.id}'),
                onTap: () => MediaPreviewWidget.openVideoPlayer(
                  context,
                  videoUrl: resolvedVideoUrl,
                  title: issue.title,
                ),
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.55),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white70, width: 2),
                  ),
                  child: const Icon(
                    Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 38,
                  ),
                ),
              ),
            ),

          // 3. Delicate Bottom-Only Scrim (Keeps upper & middle video clear)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 220,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.7),
                  ],
                ),
              ),
            ),
          ),

          // 4. Compact Bottom-Left Info Overlay
          Positioned(
            left: 16,
            right: 80,
            bottom: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      key: Key('reelSectionTag_${issue.id}'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.categorySurfaceFor(
                          issue.category,
                          isDark: true,
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: AppColors.categoryColorFor(issue.category)
                              .withValues(alpha: 0.4),
                          width: 1,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.campaign_outlined,
                            size: 12,
                            color: AppColors.categoryColorFor(issue.category),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            StringFormatters.humanize(issue.category).toUpperCase(),
                            style: TextStyle(
                              color: AppColors.categoryColorFor(issue.category),
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        '${issue.ward} • ${formatRelativeTime(issue.createdAt)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  issue.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                    shadows: [
                      Shadow(
                        color: Colors.black54,
                        offset: Offset(0, 1),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                InkWell(
                  key: Key('reelReporter_${issue.id}'),
                  onTap: () => openReporterProfile(context, ref, issue.reporterId),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Text(
                      '@${issue.reporterLabel}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 5. Right-Rail Action Buttons (Instagram / TikTok style)
          Positioned(
            right: 12,
            bottom: 24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Upvote Button
                _ReelActionButton(
                  key: Key('reelUpvoteButton_${issue.id}'),
                  icon: issue.hasUpvoted
                      ? Icons.thumb_up
                      : Icons.thumb_up_outlined,
                  iconColor: issue.hasUpvoted ? AppColors.brand : Colors.white,
                  label: '${issue.upvotesCount}',
                  onTap: () {
                    ref.read(multiTypeFeedProvider.notifier).toggleUpvote(
                          issue.id,
                          issue.latitude,
                          issue.longitude,
                          currentlyUpvoted: issue.hasUpvoted,
                        );
                  },
                ),
                const SizedBox(height: 16),
                // Comment / Details Button
                _ReelActionButton(
                  key: Key('reelCommentButton_${issue.id}'),
                  icon: Icons.chat_bubble_outline_rounded,
                  iconColor: Colors.white,
                  label: '${issue.commentsCount}',
                  onTap: () => showCommentsBottomSheet(
                    context,
                    issueId: issue.id,
                    title: issue.title,
                  ),
                ),
                const SizedBox(height: 16),
                // Share Button
                _ReelActionButton(
                  key: Key('reelShareButton_${issue.id}'),
                  icon: Icons.share_outlined,
                  iconColor: Colors.white,
                  label: 'Share',
                  onTap: () {
                    SharePlus.instance.share(
                      ShareParams(
                        text:
                            '${issue.title}\n\nCheck out this civic reel on LocalLens: locallens://issue/${issue.id}',
                      ),
                    );
                  },
                ),
                if (isVideo && resolvedVideoUrl != null) ...[
                  const SizedBox(height: 16),
                  _ReelActionButton(
                    key: Key('reelPlaySideButton_${issue.id}'),
                    icon: Icons.play_circle_outline_rounded,
                    iconColor: Colors.white,
                    label: 'Video',
                    onTap: () => MediaPreviewWidget.openVideoPlayer(
                      context,
                      videoUrl: resolvedVideoUrl,
                      title: issue.title,
                    ),
                  ),
                ],
              ],
            ),
          ),

          // 6. Index chip
          Positioned(
            top: MediaQuery.of(context).padding.top + 60,
            right: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '${index + 1}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    return Container(
      color: const Color(0xFF14171F),
      alignment: Alignment.center,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.image_outlined, color: Colors.white38, size: 56),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              issue.title,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReelActionButton extends StatelessWidget {
  const _ReelActionButton({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.35),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 24),
          ),
          const SizedBox(height: 4),
          Text(
            label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
              shadows: [
                Shadow(
                  color: Colors.black54,
                  offset: Offset(0, 1),
                  blurRadius: 3,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}