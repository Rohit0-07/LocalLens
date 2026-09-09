import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/feedback/error_copy.dart';
import '../../../../core/router/route_paths.dart';
import '../../../../core/l10n/app_strings.dart';
import '../../../../core/services/location_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/media_url.dart';
import '../../../../core/utils/profile_navigation.dart';
import '../../../../core/utils/relative_time.dart';
import '../../../../core/utils/string_formatters.dart';
import '../../../../shared/widgets/empty_state.dart';
import '../../../../shared/widgets/media_preview_widget.dart';
import '../../../../shared/widgets/skeleton_list.dart';
import '../../../../shared/widgets/status_badge.dart';
import '../../../compose/data/media_service.dart';
import '../../../feed/domain/issue.dart';
import '../../../feed/presentation/feed_providers.dart';
import '../../../rep_dashboard/presentation/rep_dashboard_providers.dart';
import '../widgets/assigned_authority_card.dart';
import '../widgets/audit_timeline_card.dart';
import '../widgets/comments_sheet.dart';
import '../widgets/official_response_card.dart';
import '../widgets/resolution_proof_modal.dart';

final singleIssueProvider =
    FutureProvider.family<Issue, int>((ref, issueId) async {
  final repo = ref.watch(feedRepositoryProvider);
  return repo.fetchIssue(issueId);
});

/// Fetches the voter's own device location, showing a clear snackbar and
/// returning null when unavailable so callers skip the request entirely
/// (never fall back to the issue's coordinates).
Future<({double lat, double lng})?> _resolveVoterLocation(
  BuildContext context,
  WidgetRef ref,
) async {
  final coords = await ref.read(voterLocationProvider)();
  if (coords != null) return coords;
  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(context.tr('location_unavailable'))),
    );
  }
  return null;
}

class IssueDetailScreen extends ConsumerWidget {
  const IssueDetailScreen({
    super.key,
    required this.issueId,
    this.mediaService,
    this.locationService,
  });

  final int issueId;
  final MediaService? mediaService;
  final LocationService? locationService;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncIssue = ref.watch(singleIssueProvider(issueId));

    return Scaffold(
      appBar: AppBar(
        title: asyncIssue.when(
          data: (issue) => Row(
            children: [
              Expanded(
                child: Text(
                  issue.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color:
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '#$issueId',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color:
                            Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ],
          ),
          loading: () => Text('Issue #$issueId'),
          error: (err, stack) => Text('Issue #$issueId'),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: context.tr('action_refresh'),
            onPressed: () => ref.invalidate(singleIssueProvider(issueId)),
          ),
        ],
      ),
      body: asyncIssue.when(
        loading: () => const Padding(
          padding: EdgeInsets.all(16),
          child: SkeletonList(),
        ),
        error: (err, stack) => Padding(
          padding: const EdgeInsets.all(16),
          child: EmptyState(
            icon: Icons.error_outline,
            title: context.tr('issue_load_error_title'),
            message: friendlyErrorMessage(
              err,
              fallback: context.tr('issue_load_error_msg'),
            ),
            actionLabel: context.tr('action_retry'),
            onAction: () => ref.invalidate(singleIssueProvider(issueId)),
          ),
        ),
        data: (issue) {
          final officialResponses =
              ref.watch(officialResponsesProvider(issueId)).asData?.value ?? [];

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(singleIssueProvider(issueId)),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                // Header Row
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Reporter Profile Link
                          InkWell(
                            key: Key('issueDetailReporter_${issue.id}'),
                            onTap: () => openReporterProfile(
                                context, ref, issue.reporterId),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (issue.isAnonymous) ...[
                                    Icon(Icons.face_retouching_natural,
                                        size: 18, color: AppColors.anonMask),
                                    const SizedBox(width: 6),
                                  ] else ...[
                                    CircleAvatar(
                                      radius: 11,
                                      backgroundColor: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.15),
                                      child: Icon(Icons.person,
                                          size: 14,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  Flexible(
                                    child: Text(
                                      issue.reporterLabel,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Icon(
                                    Icons.arrow_forward_ios_rounded,
                                    size: 10,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                                ],
                              ),
                            ),
                          ),
                          // Ward and Timestamp row (Independent InkWell)
                          Row(
                            children: [
                              Flexible(
                                child: InkWell(
                                  key: Key('issueDetailWardLink_${issue.id}'),
                                  onTap: () => context.push(
                                    RoutePaths.wardDetailFor(
                                      StringFormatters.toWardSlug(issue.ward),
                                    ),
                                  ),
                                  borderRadius: BorderRadius.circular(4),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                        vertical: 2, horizontal: 2),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.location_on_rounded,
                                          size: 13,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .primary,
                                        ),
                                        const SizedBox(width: 3),
                                        Flexible(
                                          child: Text(
                                            issue.ward,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  color: Theme.of(context)
                                                      .colorScheme
                                                      .primary,
                                                  fontWeight: FontWeight.w700,
                                                  decoration:
                                                      TextDecoration.underline,
                                                  decorationColor: Theme.of(context)
                                                      .colorScheme
                                                      .primary
                                                      .withValues(alpha: 0.5),
                                                ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              Text(
                                ' • ${formatRelativeTime(issue.createdAt)}',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    StatusBadge(status: issue.status),
                  ],
                ),
                const SizedBox(height: 16),

                // Title and Description
                Text(
                  issue.title,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                ),
                if (issue.description.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    issue.description,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ],
                if (issue.mediaUrls.isNotEmpty ||
                    (issue.videoUrl != null && issue.videoUrl!.isNotEmpty) ||
                    (issue.resolutionProof != null &&
                        issue.resolutionProof!.isNotEmpty)) ...[
                  const SizedBox(height: 16),
                  MediaPreviewWidget(
                    key: Key('issueDetailMedia_${issue.id}'),
                    mediaUrls: issue.mediaUrls,
                    videoUrl: issue.videoUrl,
                    resolutionProof: issue.resolutionProof,
                    maxHeight: 260,
                    heroTagPrefix: 'detail_${issue.id}',
                  ),
                ],
                const SizedBox(height: 16),

                // Tags & Upvote Row
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Chip(
                            label: Text(
                              issue.category.toUpperCase(),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                          if (issue.isFuzzed)
                            Chip(
                              avatar: const Icon(Icons.blur_on, size: 16),
                              label: Text(context.tr('issue_location_fuzzed')),
                            ),
                          if (issue.isShielded)
                            Chip(
                              avatar: Icon(Icons.shield_outlined,
                                  size: 16, color: AppColors.anonMask),
                              label: Text(context.tr('issue_shielded_mode')),
                            ),
                        ],
                      ),
                    ),
                    OutlinedButton.icon(
                      key: Key('upvote_button_${issue.id}'),
                      onPressed: () async {
                        final coords = await _resolveVoterLocation(context, ref);
                        if (coords == null) return;
                        try {
                          await ref
                              .read(multiTypeFeedProvider.notifier)
                              .toggleUpvote(
                                issue.id,
                                coords.lat,
                                coords.lng,
                                currentlyUpvoted: issue.hasUpvoted,
                              );
                          ref.invalidate(singleIssueProvider(issueId));
                        } catch (err) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(upvoteErrorMessage(err)),
                              ),
                            );
                          }
                        }
                      },
                      icon: Icon(
                        issue.hasUpvoted
                            ? Icons.thumb_up
                            : Icons.thumb_up_outlined,
                        size: 18,
                        color: issue.hasUpvoted
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      label: Text(
                        '${issue.upvotesCount}',
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: issue.hasUpvoted
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                  fontWeight: issue.hasUpvoted
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: issue.hasUpvoted
                            ? Theme.of(context).colorScheme.primaryContainer
                            : Colors.transparent,
                        side: BorderSide(
                          color: issue.hasUpvoted
                            ? Theme.of(context).colorScheme.primary
                            : Theme.of(context).colorScheme.outlineVariant,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      key: Key('topCommentButton_${issue.id}'),
                      onPressed: () => showCommentsBottomSheet(
                        context,
                        issueId: issue.id,
                        title: issue.title,
                      ),
                      icon: Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 18,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      label: Text(
                        '${issue.commentsCount}',
                        style:
                            Theme.of(context).textTheme.labelMedium?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                        visualDensity: VisualDensity.compact,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Interactive Ward Banner Linking to Ward Hub
                InkWell(
                  key: Key('issueDetailWardBanner_${issue.id}'),
                  onTap: () => context.push(
                    RoutePaths.wardDetailFor(
                      StringFormatters.toWardSlug(issue.ward),
                    ),
                  ),
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.6),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Theme.of(context)
                            .colorScheme
                            .primary
                            .withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Theme.of(context)
                                .colorScheme
                                .primary
                                .withValues(alpha: 0.12),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.location_city_rounded,
                            size: 18,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                issue.ward,
                                style: Theme.of(context)
                                    .textTheme
                                    .bodyMedium
                                    ?.copyWith(
                                      fontWeight: FontWeight.bold,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                              ),
                              Text(
                                'Explore ward discussion, local notices & civic reps',
                                style: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 11,
                                    ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_ios_rounded,
                          size: 13,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 32),

                // Assigned Department Authority
                AssignedAuthorityCard(
                  issue: issue,
                  onReportSubmitted: () {
                    ref.invalidate(singleIssueProvider(issueId));
                  },
                ),
                const SizedBox(height: 16),

                // Rich Detailed Audit Timeline
                AuditTimelineCard(
                  issue: issue,
                  officialResponses: officialResponses,
                ),
                const Divider(height: 32),

                // Official Representative Responses
                if (officialResponses.isNotEmpty) ...[
                  ...officialResponses
                      .map((res) => OfficialResponseCard(response: res)),
                  const Divider(height: 32),
                ],

                // Community Verification Quorum Widget
                _CommunityVerificationWidget(
                  issue: issue,
                  issueId: issueId,
                  mediaService: mediaService,
                  locationService: locationService,
                ),
                const SizedBox(height: 80),
              ],
            ),
          );
        },
      ),
    );
  }
}

void _showFullscreenMediaDialog(BuildContext context, String url) {
  final resolved = resolveMediaUrl(url);
  showDialog<void>(
    context: context,
    builder: (ctx) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (resolved.isNotEmpty)
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                resolved,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => const Padding(
                  padding: EdgeInsets.all(32),
                  child: Icon(Icons.broken_image, size: 48),
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.all(24),
              child: Text(url),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _CommunityVerificationWidget extends ConsumerWidget {
  const _CommunityVerificationWidget({
    required this.issue,
    required this.issueId,
    this.mediaService,
    this.locationService,
  });

  final Issue issue;
  final int issueId;
  final MediaService? mediaService;
  final LocationService? locationService;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isPending = issue.status == 'pending_quorum';
    final isResolved = issue.status == 'resolved';

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  isResolved ? Icons.emoji_events_rounded : Icons.people_alt_rounded,
                  color: isResolved ? AppColors.resolved : AppColors.verified,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    isResolved ? 'Civic Win Verified' : context.tr('issue_quorum_title'),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: (isResolved ? AppColors.resolved : AppColors.verified)
                        .withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                        color: (isResolved ? AppColors.resolved : AppColors.verified)
                            .withValues(alpha: 0.4)),
                  ),
                  child: Text(
                    '${isResolved ? 3 : issue.confirmationsCount}/3 verified',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isResolved ? AppColors.resolved : AppColors.verified,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              isResolved
                  ? 'Resolution confirmed by neighborhood quorum and recorded as a civic win'
                  : context.tr('issue_quorum_subtitle'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),

            // Social Proof Post Card for Resolution Proof
            if ((issue.resolutionProof != null &&
                    issue.resolutionProof!.trim().isNotEmpty) ||
                isResolved ||
                issue.resolvedBy != null) ...[
              Container(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: AppColors.resolved.withValues(alpha: 0.35),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Resolver Attribution Row
                    InkWell(
                      key: const Key('resolverProfileLink'),
                      onTap: () {
                        if (issue.resolutionType == 'community' &&
                            issue.reporterId != null) {
                          openReporterProfile(context, ref, issue.reporterId);
                        } else {
                          final repUserId = issue.assignedRepresentative?.userId ??
                              int.tryParse(issue.assignedRepresentative?.id ?? '');
                          if (repUserId != null) {
                            openReporterProfile(context, ref, repUserId);
                          } else if (issue.reporterId != null) {
                            openReporterProfile(context, ref, issue.reporterId);
                          } else {
                            ScaffoldMessenger.of(context).hideCurrentSnackBar();
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  issue.resolvedBy != null
                                      ? 'Resolved by ${issue.resolvedBy}'
                                      : 'Resolution verified by community quorum.',
                                ),
                                duration: const Duration(seconds: 2),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                          }
                        }
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor:
                                  AppColors.resolved.withValues(alpha: 0.15),
                              backgroundImage: (issue.resolutionType == 'community' &&
                                      issue.reporterPhotoUrl != null &&
                                      issue.reporterPhotoUrl!.isNotEmpty)
                                  ? NetworkImage(
                                      resolveMediaUrl(issue.reporterPhotoUrl!))
                                  : null,
                              child: (issue.resolutionType == 'community' &&
                                      issue.reporterPhotoUrl != null &&
                                      issue.reporterPhotoUrl!.isNotEmpty)
                                  ? null
                                  : const Icon(
                                      Icons.verified_rounded,
                                      size: 20,
                                      color: AppColors.resolved,
                                    ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          issue.resolvedBy ??
                                              (issue.assignedRepresentative
                                                      ?.officialName ??
                                                  'Community Member'),
                                          style: theme.textTheme.titleSmall
                                              ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: ((issue.resolutionType ==
                                                            'community' &&
                                                        issue.reporterId !=
                                                            null) ||
                                                    issue.assignedRepresentative
                                                            ?.userId !=
                                                        null)
                                                ? colorScheme.primary
                                                : colorScheme.onSurface,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if ((issue.resolutionType ==
                                                  'community' &&
                                              issue.reporterId != null) ||
                                          issue.assignedRepresentative?.userId !=
                                              null) ...[
                                        const SizedBox(width: 4),
                                        Icon(
                                          Icons.open_in_new_rounded,
                                          size: 13,
                                          color: colorScheme.primary,
                                        ),
                                      ],
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 6, vertical: 1),
                                        decoration: BoxDecoration(
                                          color: AppColors.resolved
                                              .withValues(alpha: 0.15),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          issue.resolutionType == 'official'
                                              ? 'Official Authority'
                                              : 'Civic Resolver',
                                          style: const TextStyle(
                                            color: AppColors.resolved,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Row(
                                    children: [
                                      Icon(
                                        Icons.schedule,
                                        size: 12,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        issue.resolvedAt != null
                                            ? 'Submitted ${formatRelativeTime(issue.resolvedAt!)}'
                                            : 'Resolution proof submitted',
                                        style:
                                            theme.textTheme.bodySmall?.copyWith(
                                          color: colorScheme.onSurfaceVariant,
                                          fontSize: 11,
                                        ),
                                      ),
                                      Text(
                                        ' • Verified GPS',
                                        style: TextStyle(
                                          color: Colors.green.shade700,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    // Full-width High Quality Image Card with GPS & Zoom badges
                    if (issue.resolutionProof != null &&
                        (issue.resolutionProof!.startsWith('/') ||
                            issue.resolutionProof!.startsWith('http')))
                      GestureDetector(
                        key: const Key('community_proof_image_tap'),
                        onTap: () => _showFullscreenMediaDialog(
                          context,
                          issue.resolutionProof!,
                        ),
                        child: Stack(
                          children: [
                            Image.network(
                              resolveMediaUrl(issue.resolutionProof!),
                              height: 220,
                              width: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) =>
                                  Container(
                                height: 100,
                                alignment: Alignment.center,
                                child: const Icon(Icons.broken_image,
                                    color: AppColors.resolved, size: 36),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: Colors.green.shade700,
                                  borderRadius: BorderRadius.circular(6),
                                  boxShadow: const [
                                    BoxShadow(
                                      color: Colors.black26,
                                      blurRadius: 4,
                                    ),
                                  ],
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text('📍',
                                        style: TextStyle(fontSize: 12)),
                                    SizedBox(width: 4),
                                    Text(
                                      'GPS Verified On-Site Proof',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              bottom: 8,
                              right: 8,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.7),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(Icons.zoom_in_rounded,
                                        color: Colors.white, size: 14),
                                    SizedBox(width: 3),
                                    Text(
                                      'Tap to expand',
                                      style: TextStyle(
                                          color: Colors.white, fontSize: 10),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else if (issue.resolutionProof != null &&
                        issue.resolutionProof!.trim().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          issue.resolutionProof!,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),

                    // Resolution notes / caption
                    if (issue.resolutionNotes != null &&
                        issue.resolutionNotes!.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colorScheme.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.format_quote_rounded,
                                size: 16,
                                color: AppColors.resolved,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  issue.resolutionNotes!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: colorScheme.onSurface,
                                    height: 1.3,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
            ],

            Text(
              '${context.tr('quorum_progress')} ${issue.confirmationsCount} / 3',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: (issue.confirmationsCount / 3).clamp(0.0, 1.0),
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
              color: isResolved ? AppColors.resolved : AppColors.verified,
            ),
            const SizedBox(height: 8),

            // Neighbor confirmation badges stack
            Row(
              children: [
                for (int i = 0; i < 3; i++) ...[
                  Container(
                    width: 24,
                    height: 24,
                    margin: const EdgeInsets.only(right: 6),
                    decoration: BoxDecoration(
                      color: i < issue.confirmationsCount
                          ? (isResolved
                              ? AppColors.resolved
                              : AppColors.verified)
                          : colorScheme.surfaceContainerHighest,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: i < issue.confirmationsCount
                            ? Colors.transparent
                            : colorScheme.outlineVariant,
                      ),
                    ),
                    child: Icon(
                      i < issue.confirmationsCount
                          ? Icons.check_rounded
                          : Icons.person_outline_rounded,
                      size: 14,
                      color: i < issue.confirmationsCount
                          ? Colors.white
                          : colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    isResolved
                        ? 'Verified by 3+ neighbors ✓'
                        : issue.confirmationsCount == 0
                            ? 'Awaiting neighbor verifications'
                            : issue.confirmationsCount == 1
                                ? '1 neighbor confirmed this fix'
                                : '${issue.confirmationsCount} neighbors confirmed (1 more needed)',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: isResolved
                          ? AppColors.resolved
                          : AppColors.verified,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (isPending) ...[
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('quorum_vote_confirm'),
                      icon: const Icon(Icons.check_circle_outline,
                          color: AppColors.resolved),
                      label: Text(context.tr('quorum_confirm')),
                       onPressed: () async {
                         final coords = await _resolveVoterLocation(context, ref);
                         if (coords == null) return;
                         final repo = ref.read(feedRepositoryProvider);
                         try {
                           await repo.voteQuorum(
                             issueId: issueId,
                             vote: 'confirm',
                             latitude: coords.lat,
                             longitude: coords.lng,
                           );
                          ref.invalidate(singleIssueProvider(issueId));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  context.tr('quorum_confirm_submitted'),
                                ),
                              ),
                            );
                          }
                        } catch (err) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  friendlyErrorMessage(
                                    err,
                                    fallback: context.tr('quorum_vote_failed'),
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('quorum_vote_dispute'),
                      icon: const Icon(Icons.highlight_off_rounded,
                          color: AppColors.urgent),
                      label: Text(context.tr('quorum_dispute')),
                       onPressed: () async {
                         final coords = await _resolveVoterLocation(context, ref);
                         if (coords == null) return;
                         final repo = ref.read(feedRepositoryProvider);
                         try {
                           await repo.voteQuorum(
                             issueId: issueId,
                             vote: 'dispute',
                             latitude: coords.lat,
                             longitude: coords.lng,
                           );
                          ref.invalidate(singleIssueProvider(issueId));
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  context.tr('quorum_dispute_submitted'),
                                ),
                              ),
                            );
                          }
                        } catch (err) {
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  friendlyErrorMessage(
                                    err,
                                    fallback: context.tr('quorum_vote_failed'),
                                  ),
                                ),
                              ),
                            );
                          }
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                context.tr('quorum_note'),
                style: theme.textTheme.labelSmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ] else if (!isResolved) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('submit_resolution_button'),
                  icon: const Icon(Icons.photo_camera_rounded),
                  label: Text(context.tr('submit_resolution_proof')),
                  onPressed: () => ResolutionProofModal.show(
                    context,
                    issueId: issueId,
                    initialLat: issue.latitude,
                    initialLng: issue.longitude,
                    mediaService: mediaService,
                    locationService: locationService,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
