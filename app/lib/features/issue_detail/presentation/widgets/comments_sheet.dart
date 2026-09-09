import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/profile_navigation.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../auth/presentation/widgets/guest_guard.dart';
import '../../../profile/presentation/profile_providers.dart';
import '../../../ward/presentation/screens/local_talk_detail_screen.dart';
import 'comments_section.dart';

/// Opens a modal bottom sheet hover card for Issue comments, allowing users to
/// view discussion threads and post replies without leaving the current screen.
Future<void> showCommentsBottomSheet(
  BuildContext context, {
  required int issueId,
  String? title,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (ctx) => DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollController) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(ctx).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Top drag pill
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Theme.of(ctx)
                        .colorScheme
                        .onSurfaceVariant
                        .withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 20,
                      color: Theme.of(ctx).colorScheme.primary,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title ?? 'Comments',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                      ),
                    ),
                    IconButton(
                      key: const Key('closeCommentsSheetButton'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollController,
                  child: CommentsSection(issueId: issueId),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Opens a modal bottom sheet hover card for Local Talk posts.
Future<void> showLocalTalkCommentsBottomSheet(
  BuildContext context, {
  required int postId,
  String? postTitle,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (ctx) => _LocalTalkCommentsSheet(
      postId: postId,
      postTitle: postTitle,
    ),
  );
}

class _LocalTalkCommentsSheet extends ConsumerStatefulWidget {
  const _LocalTalkCommentsSheet({
    required this.postId,
    this.postTitle,
  });

  final int postId;
  final String? postTitle;

  @override
  ConsumerState<_LocalTalkCommentsSheet> createState() =>
      _LocalTalkCommentsSheetState();
}

class _LocalTalkCommentsSheetState
    extends ConsumerState<_LocalTalkCommentsSheet> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<LocalTalkComment> _comments = [];
  bool _isPosting = false;

  @override
  void initState() {
    super.initState();
    _initSampleComments();
  }

  void _initSampleComments() {
    final title = (widget.postTitle ?? '').toLowerCase();
    if (title.contains('water')) {
      _comments.addAll([
        LocalTalkComment(
          id: 101,
          authorName: 'Farah Ansari',
          authorId: 5,
          content: 'Tap pressure dropped in Wing B as well since morning.',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        LocalTalkComment(
          id: 102,
          authorName: 'Rahul Kadam',
          authorId: 6,
          content: 'BMC pipeline maintenance was scheduled today.',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      ]);
    } else if (title.contains('road') || title.contains('traffic')) {
      _comments.addAll([
        LocalTalkComment(
          id: 201,
          authorName: 'Vikram Patil',
          authorId: 4,
          content: 'Taking the metro route to avoid the resurfacing road block.',
          createdAt: DateTime.now().subtract(const Duration(hours: 2)),
        ),
        LocalTalkComment(
          id: 202,
          authorName: 'Meera Iyer',
          authorId: 2,
          content: 'Diversion signs have been placed at Solitaire junction.',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      ]);
    } else {
      _comments.addAll([
        LocalTalkComment(
          id: 301,
          authorName: 'Asha Deshmukh',
          authorId: 3,
          content: 'Helpful neighborhood update, thanks for posting this here!',
          createdAt: DateTime.now().subtract(const Duration(hours: 3)),
        ),
        LocalTalkComment(
          id: 302,
          authorName: 'Kavita Menon',
          authorId: 12,
          content: 'Resident committee is tracking this closely.',
          createdAt: DateTime.now().subtract(const Duration(hours: 1)),
        ),
      ]);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendReply() {
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final session = ref.read(sessionProvider);
    if (session == null || session.isGuest) {
      showDialog(context: context, builder: (_) => const GuestGuard());
      return;
    }

    setState(() {
      _isPosting = true;
      final profile = ref.read(userProfileProvider).valueOrNull;
      final uid = int.tryParse(session.userId.toString());
      final authorName = (profile?.displayName != null &&
              profile!.displayName!.trim().isNotEmpty)
          ? profile.displayName!.trim()
          : (uid != null ? 'User $uid' : 'You');
      final newComment = LocalTalkComment(
        id: DateTime.now().microsecondsSinceEpoch,
        authorName: authorName,
        authorId: uid,
        content: text,
        createdAt: DateTime.now(),
        isMe: true,
      );
      _comments.add(newComment);
      _controller.clear();
      _isPosting = false;
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      expand: false,
      builder: (_, scrollController) => SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            children: [
              // Top drag pill
              Center(
                child: Container(
                  margin: const EdgeInsets.only(top: 10, bottom: 6),
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.forum_outlined,
                      size: 20,
                      color: AppColors.brand,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        widget.postTitle ?? 'Discussion',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      key: const Key('closeLocalTalkCommentsSheetButton'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              // Comments List
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  itemCount: _comments.length,
                  itemBuilder: (context, index) {
                    final comment = _comments[index];
                    return Container(
                      key: Key('talkComment_${comment.id}'),
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: comment.isMe
                            ? AppColors.brand
                                .withValues(alpha: isDark ? 0.15 : 0.08)
                            : (isDark
                                ? AppColors.darkCard
                                : AppColors.lightSurface),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: comment.isMe
                              ? AppColors.brand.withValues(alpha: 0.3)
                              : (isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder),
                          width: 1,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              InkWell(
                                onTap: () => openReporterProfile(
                                  context,
                                  ref,
                                  comment.authorId,
                                ),
                                borderRadius: BorderRadius.circular(6),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    CircleAvatar(
                                      radius: 12,
                                      backgroundColor: comment.isMe
                                          ? AppColors.brand
                                          : AppColors.brand
                                              .withValues(alpha: 0.2),
                                      child: Text(
                                        comment.authorName
                                            .substring(0, 1)
                                            .toUpperCase(),
                                        style: TextStyle(
                                          color: comment.isMe
                                              ? Colors.white
                                              : AppColors.brand,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      comment.authorName,
                                      style:
                                          theme.textTheme.labelMedium?.copyWith(
                                        fontWeight: FontWeight.bold,
                                        color:
                                            comment.isMe ? AppColors.brand : null,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const Spacer(),
                              Text(
                                '${comment.createdAt.hour.toString().padLeft(2, '0')}:${comment.createdAt.minute.toString().padLeft(2, '0')}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontSize: 11,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            comment.content,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              // Bottom Composer
              Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                decoration: BoxDecoration(
                  border: Border(
                    top: BorderSide(color: colorScheme.outlineVariant),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('localTalkReplyField'),
                        controller: _controller,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: 'Add to the discussion...',
                          hintStyle: TextStyle(
                            color: colorScheme.onSurfaceVariant
                                .withValues(alpha: 0.7),
                            fontSize: 14,
                          ),
                          isDense: true,
                          filled: true,
                          fillColor: colorScheme.surfaceContainerHighest,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(22),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      key: const Key('localTalkSendButton'),
                      style: IconButton.styleFrom(
                        backgroundColor: AppColors.brand,
                        foregroundColor: Colors.white,
                      ),
                      icon: _isPosting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : const Icon(Icons.send_rounded, size: 20),
                      onPressed: _isPosting ? null : _sendReply,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
