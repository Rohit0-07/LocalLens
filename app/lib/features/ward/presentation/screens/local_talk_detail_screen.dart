import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/profile_navigation.dart';
import '../../../../shared/widgets/media_preview_widget.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../auth/presentation/widgets/guest_guard.dart';
import '../../../profile/presentation/profile_providers.dart';
import '../../domain/local_talk_post.dart';

class LocalTalkComment {
  final int id;
  final String authorName;
  final int? authorId;
  final String content;
  final DateTime createdAt;
  final bool isMe;

  const LocalTalkComment({
    required this.id,
    required this.authorName,
    this.authorId,
    required this.content,
    required this.createdAt,
    this.isMe = false,
  });
}

/// Detailed view for a Local Talk post, complete with full discussion history,
/// author profile link, media preview, and reply / chat composer.
class LocalTalkDetailScreen extends ConsumerStatefulWidget {
  final int talkId;
  final LocalTalkPost? initialPost;

  const LocalTalkDetailScreen({
    super.key,
    required this.talkId,
    this.initialPost,
  });

  @override
  ConsumerState<LocalTalkDetailScreen> createState() =>
      _LocalTalkDetailScreenState();
}

class _LocalTalkDetailScreenState extends ConsumerState<LocalTalkDetailScreen> {
  late LocalTalkPost _post;
  final TextEditingController _replyController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final List<LocalTalkComment> _comments = [];
  bool _isPosting = false;

  @override
  void initState() {
    super.initState();
    _post = widget.initialPost ?? _lookupSeedPost(widget.talkId);
    _initSampleComments();
  }

  static const _defaultAuthors = [
    (id: 3, name: 'Asha Deshmukh'),
    (id: 4, name: 'Vikram Patil'),
    (id: 5, name: 'Farah Ansari'),
    (id: 6, name: 'Rahul Kadam'),
    (id: 7, name: 'Sneha Kulkarni'),
    (id: 8, name: 'Priya Nair'),
    (id: 2, name: 'Meera Iyer'),
    (id: 11, name: 'Amit Shah'),
    (id: 12, name: 'Kavita Menon'),
    (id: 13, name: 'Rohit Verma'),
  ];

  static LocalTalkPost _lookupSeedPost(int talkId) {
    switch (talkId) {
      case 1:
        return LocalTalkPost(
          id: 1,
          wardSlug: 'ward-45-urban-central',
          authorId: 3,
          authorName: 'Asha Deshmukh',
          title: 'Anyone else noticing low water pressure near Chakala metro?',
          body:
              'For the past two mornings tap water pressure is very weak on the 3rd floor. Has the society booster pump failed or is it an issue from the BMC main pipeline?',
          topic: 'Water Supply',
          repliesCount: 4,
          latitude: 19.1141,
          longitude: 72.8702,
          createdAt: DateTime(2026, 8, 10, 9, 0),
        );
      case 2:
        return LocalTalkPost(
          id: 2,
          wardSlug: 'ward-45-urban-central',
          authorId: 4,
          authorName: 'Vikram Patil',
          title: 'MIDC Central Road resurfacing work started today',
          body:
              'Spotted road rollers and asphalt mixers near Solitaire Corporate Park. Expect diversions on the Kurla road route during evening rush.',
          topic: 'Roads & Traffic',
          repliesCount: 4,
          latitude: 19.113,
          longitude: 72.869,
          createdAt: DateTime(2026, 8, 11, 10, 30),
        );
      case 3:
        return LocalTalkPost(
          id: 3,
          wardSlug: 'ward-18-coastal-west',
          authorId: 8,
          authorName: 'Priya Nair',
          title: 'Tree plantation drive near Carter Road this Saturday morning',
          body:
              'Resident volunteers are gathering at 7:30 AM opposite Joggers Park to plant native flowering saplings. All neighbors and children welcome to join!',
          topic: 'Environment',
          repliesCount: 4,
          latitude: 19.056,
          longitude: 72.831,
          createdAt: DateTime(2026, 8, 10, 11, 15),
        );
      case 4:
        return LocalTalkPost(
          id: 4,
          wardSlug: 'ward-45-urban-central',
          authorId: 5,
          authorName: 'Farah Ansari',
          title: 'Scheduled power maintenance this Thursday in Sector 3 & 4?',
          body:
              'Received an SMS from Adani Electricity about a planned outage between 11 AM and 3 PM for feeder transformer upgrades. Can anyone confirm if Wing C is affected?',
          topic: 'Power & Electricity',
          repliesCount: 3,
          latitude: 19.115,
          longitude: 72.871,
          createdAt: DateTime(2026, 8, 12, 14, 0),
        );
      case 5:
        return LocalTalkPost(
          id: 5,
          wardSlug: 'ward-18-coastal-west',
          authorId: 8,
          authorName: 'Priya Nair',
          title: 'Lost friendly Beagle near Joggers Park entrance',
          body:
              'Our 2-year-old Beagle "Leo" slipped his leash near the park cafe around 8 AM. Wearing a red collar with tag. Please call or reply if spotted!',
          topic: 'Lost & Found',
          repliesCount: 4,
          latitude: 19.058,
          longitude: 72.829,
          createdAt: DateTime(2026, 8, 12, 8, 30),
        );
      case 6:
        return LocalTalkPost(
          id: 6,
          wardSlug: 'ward-45-urban-central',
          authorId: 6,
          authorName: 'Rahul Kadam',
          title: 'Weekend community composting workshop at Ward Center',
          body:
              'BMC K-East ward office is hosting a wet-waste composting workshop this Sunday at 10 AM. Free starter composting kits distributed to resident societies.',
          topic: 'Civic Events',
          repliesCount: 3,
          latitude: 19.112,
          longitude: 72.868,
          createdAt: DateTime(2026, 8, 13, 16, 0),
        );
      case 10:
        return LocalTalkPost(
          id: 10,
          wardSlug: 'ward-45-urban-central',
          authorName: 'Asha Deshmukh',
          authorId: 3,
          title: 'Water supply disruption tomorrow',
          body: 'Pipeline maintenance from 10 AM to 4 PM.',
          topic: 'Water Supply',
          repliesCount: 3,
          createdAt: DateTime(2026, 8, 10),
        );
      case 42:
        return LocalTalkPost(
          id: 42,
          wardSlug: 'ward-45-urban-central',
          authorName: 'Vikram Patil',
          authorId: 4,
          title: 'Road repairs on Central Road',
          body: 'Heavy machinery spotted today near the flyover.',
          topic: 'Roads & Traffic',
          repliesCount: 3,
          createdAt: DateTime(2026, 8, 10),
        );
      case 100:
        return LocalTalkPost(
          id: 100,
          wardSlug: 'ward-45-urban-central',
          authorId: 2,
          authorName: 'Meera Iyer',
          title: 'Public Consultation: Ward 45 Open Spaces & Park Upgrades',
          body:
              'Inviting ideas and priorities from all local residents regarding garden benches, walking tracks, and lighting in community parks.',
          topic: 'Civic Events',
          repliesCount: 3,
          createdAt: DateTime(2026, 8, 14, 11, 0),
        );
      default:
        final fallbackAuthor =
            _defaultAuthors[(talkId.abs() - 1) % _defaultAuthors.length];
        return LocalTalkPost(
          id: talkId,
          wardSlug: 'ward-45-urban-central',
          authorId: fallbackAuthor.id,
          authorName: fallbackAuthor.name,
          title: 'Local Ward Discussion #$talkId',
          body:
              'Hyperlocal community updates, municipal service notices, and resident discussion for this ward area.',
          topic: 'General',
          repliesCount: 3,
          createdAt: DateTime.now().subtract(const Duration(hours: 4)),
        );
    }
  }

  void _initSampleComments() {
    final lowerTopic = _post.topic.toLowerCase();
    final lowerTitle = _post.title.toLowerCase();

    if (lowerTopic.contains('water') || lowerTitle.contains('water')) {
      _comments.addAll([
        LocalTalkComment(
          id: 101,
          authorName: 'Farah Ansari',
          authorId: 5,
          content:
              'Yes, same issue in Wing B since 7 AM today. Tap pressure drops significantly above 2nd floor.',
          createdAt: _post.createdAt.add(const Duration(minutes: 25)),
        ),
        LocalTalkComment(
          id: 102,
          authorName: 'Rahul Kadam',
          authorId: 6,
          content:
              'Spoke with society manager, BMC pipeline pressure drop was reported across Chakala junction.',
          createdAt: _post.createdAt.add(const Duration(minutes: 50)),
        ),
        LocalTalkComment(
          id: 103,
          authorName: 'Meera Iyer',
          authorId: 2,
          content:
              'B Ward maintenance van is currently investigating at the pump station. Expected normal pressure by 2 PM.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 15)),
        ),
        LocalTalkComment(
          id: 104,
          authorName: 'Rajesh Shinde',
          authorId: 9,
          content: 'Thanks for the timely update! Stored water in tanks just in case.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 40)),
        ),
      ]);
    } else if (lowerTopic.contains('road') ||
        lowerTopic.contains('traffic') ||
        lowerTitle.contains('road') ||
        lowerTitle.contains('traffic')) {
      _comments.addAll([
        LocalTalkComment(
          id: 201,
          authorName: 'Vikram Patil',
          authorId: 4,
          content: 'Thanks for the heads up! Will take the metro instead of Central Road today.',
          createdAt: _post.createdAt.add(const Duration(minutes: 20)),
        ),
        LocalTalkComment(
          id: 202,
          authorName: 'Meera Iyer',
          authorId: 2,
          content: 'Diversion signs have been placed at Solitaire junction. Heavy vehicles routed via MIDC Cross Rd 2.',
          createdAt: _post.createdAt.add(const Duration(minutes: 45)),
        ),
        LocalTalkComment(
          id: 203,
          authorName: 'Sneha Kulkarni',
          authorId: 7,
          content: 'Appreciate the quick resurfacing work, the stretch had bad craters since the rain.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 10)),
        ),
        LocalTalkComment(
          id: 204,
          authorName: 'Amit Shah',
          authorId: 11,
          content: 'Traffic police is also managing the intersection near the flyover now.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 35)),
        ),
      ]);
    } else if (lowerTopic.contains('power') ||
        lowerTopic.contains('electric') ||
        lowerTitle.contains('power') ||
        lowerTitle.contains('outage')) {
      _comments.addAll([
        LocalTalkComment(
          id: 301,
          authorName: 'Farah Ansari',
          authorId: 5,
          content: 'Adani Electricity issued an advisory for feeder transformer upgrades between 11 AM and 3 PM.',
          createdAt: _post.createdAt.add(const Duration(minutes: 15)),
        ),
        LocalTalkComment(
          id: 302,
          authorName: 'Meera Iyer',
          authorId: 2,
          content: 'Planned feeder maintenance in Sector 3 & 4. Emergency hospital supply lines stay active.',
          createdAt: _post.createdAt.add(const Duration(minutes: 35)),
        ),
        LocalTalkComment(
          id: 303,
          authorName: 'Kavita Menon',
          authorId: 12,
          content: 'Good to know in advance, rescheduling my work-from-home calls accordingly.',
          createdAt: _post.createdAt.add(const Duration(hours: 1)),
        ),
      ]);
    } else if (lowerTopic.contains('lost') ||
        lowerTopic.contains('pet') ||
        lowerTitle.contains('beagle') ||
        lowerTitle.contains('lost')) {
      _comments.addAll([
        LocalTalkComment(
          id: 401,
          authorName: 'Rohit Verma',
          authorId: 13,
          content: 'Saw a friendly Beagle near the park chai stall around 9 AM! Hope he gets reunited soon.',
          createdAt: _post.createdAt.add(const Duration(minutes: 20)),
        ),
        LocalTalkComment(
          id: 402,
          authorName: 'Rahul Kadam',
          authorId: 6,
          content: 'Building security guards on Carter Road have been alerted with his photo.',
          createdAt: _post.createdAt.add(const Duration(minutes: 40)),
        ),
        LocalTalkComment(
          id: 403,
          authorName: 'Vikram Patil',
          authorId: 4,
          content: 'Shared with the Bandra animal rescue WhatsApp group as well.',
          createdAt: _post.createdAt.add(const Duration(hours: 1)),
        ),
      ]);
    } else if (lowerTopic.contains('environment') ||
        lowerTopic.contains('event') ||
        lowerTopic.contains('civic') ||
        lowerTitle.contains('plantation') ||
        lowerTitle.contains('workshop')) {
      _comments.addAll([
        LocalTalkComment(
          id: 501,
          authorName: 'Sneha Kulkarni',
          authorId: 7,
          content: 'Count me in! Bringing saplings and a watering can.',
          createdAt: _post.createdAt.add(const Duration(minutes: 25)),
        ),
        LocalTalkComment(
          id: 502,
          authorName: 'Priya Nair',
          authorId: 8,
          content: 'Great community initiative, shared with our building resident association.',
          createdAt: _post.createdAt.add(const Duration(minutes: 55)),
        ),
        LocalTalkComment(
          id: 503,
          authorName: 'Meera Iyer',
          authorId: 2,
          content: 'Municipal compost bags and saplings will be provided at the registration desk.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 20)),
        ),
      ]);
    } else {
      _comments.addAll([
        LocalTalkComment(
          id: 601,
          authorName: 'Asha Deshmukh',
          authorId: 3,
          content: 'Very helpful neighborhood update, thanks for posting this here!',
          createdAt: _post.createdAt.add(const Duration(minutes: 30)),
        ),
        LocalTalkComment(
          id: 602,
          authorName: 'Kavita Menon',
          authorId: 12,
          content: 'Spoke with our resident welfare committee, they are tracking this as well.',
          createdAt: _post.createdAt.add(const Duration(hours: 1)),
        ),
        LocalTalkComment(
          id: 603,
          authorName: 'Meera Iyer',
          authorId: 2,
          content: 'Our ward civic desk has logged this and coordinated with the local field team.',
          createdAt: _post.createdAt.add(const Duration(hours: 1, minutes: 30)),
        ),
      ]);
    }

    final targetCount = widget.initialPost != null && widget.initialPost!.repliesCount > 0
        ? widget.initialPost!.repliesCount
        : (_comments.isNotEmpty ? _comments.length : 3);

    if (_comments.length > targetCount) {
      final trimmed = _comments.take(targetCount).toList();
      _comments.clear();
      _comments.addAll(trimmed);
    }

    _post = _post.copyWith(repliesCount: _comments.length);
  }

  @override
  void dispose() {
    _replyController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _sendReply() {
    final text = _replyController.text.trim();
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
      final authorName = (profile?.displayName != null && profile!.displayName!.trim().isNotEmpty)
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
      _post = LocalTalkPost(
        id: _post.id,
        wardSlug: _post.wardSlug,
        authorName: _post.authorName,
        title: _post.title,
        body: _post.body,
        topic: _post.topic,
        repliesCount: _comments.length,
        latitude: _post.latitude,
        longitude: _post.longitude,
        createdAt: _post.createdAt,
        mediaUrls: _post.mediaUrls,
        imageUrl: _post.imageUrl,
        videoUrl: _post.videoUrl,
        authorId: _post.authorId,
      );
      _replyController.clear();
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

  void _sharePost() {
    SharePlus.instance.share(
      ShareParams(
        text:
            '${_post.title}\n\n${_post.body}\n\nDiscuss on LocalLens: locallens://talk/${_post.id}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    final hasMedia = _post.mediaUrls.isNotEmpty ||
        (_post.imageUrl != null && _post.imageUrl!.trim().isNotEmpty) ||
        (_post.videoUrl != null && _post.videoUrl!.trim().isNotEmpty);

    return Scaffold(
      key: const Key('localTalkDetailScreen'),
      appBar: AppBar(
        leading: IconButton(
          key: const Key('talkDetailBackButton'),
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(
          _post.topic,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            key: const Key('talkDetailShareButton'),
            icon: const Icon(Icons.share_outlined),
            onPressed: _sharePost,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scrollController,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                // Author Header Row
                InkWell(
                  key: const Key('talkDetailAuthor'),
                  onTap: () => openReporterProfile(context, ref, _post.authorId),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: AppColors.brand.withValues(alpha: 0.12),
                            border: Border.all(
                              color: AppColors.brand.withValues(alpha: 0.3),
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.forum_outlined,
                            size: 22,
                            color: AppColors.brand,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _post.authorName,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 6,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: AppColors.brand.withValues(alpha: 0.1),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      _post.topic.toUpperCase(),
                                      style: TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 0.5,
                                        color: AppColors.brand,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    '${_post.createdAt.day}/${_post.createdAt.month}/${_post.createdAt.year}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: colorScheme.onSurfaceVariant,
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
                const SizedBox(height: 16),

                // Post Title
                SelectableText(
                  _post.title,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                ),
                const SizedBox(height: 12),

                // Post Body
                SelectableText(
                  _post.body,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    height: 1.5,
                    color: colorScheme.onSurface,
                  ),
                ),
                const SizedBox(height: 16),

                // Media Preview if attached
                if (hasMedia) ...[
                  MediaPreviewWidget(
                    key: Key('talkDetailMedia_${_post.id}'),
                    mediaUrls: _post.mediaUrls,
                    imageUrl: _post.imageUrl,
                    videoUrl: _post.videoUrl,
                    maxHeight: 240,
                    heroTagPrefix: 'talk_detail_${_post.id}',
                  ),
                  const SizedBox(height: 16),
                ],

                const Divider(height: 32),

                // Discussion / Comments Header
                Row(
                  children: [
                    const Icon(
                      Icons.chat_bubble_outline_rounded,
                      size: 20,
                      color: AppColors.brand,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Discussion (${_comments.length})',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Comments / Chat List
                if (_comments.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    alignment: Alignment.center,
                    child: Column(
                      children: [
                        Icon(
                          Icons.forum_outlined,
                          size: 36,
                          color: colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'No replies yet. Be the first to join the conversation!',
                          style: TextStyle(
                            color: colorScheme.onSurfaceVariant,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  ..._comments.map((comment) => _buildCommentTile(context, comment)),
              ],
            ),
          ),

          // Bottom Reply Composer
          Container(
            padding: EdgeInsets.only(
              left: 16,
              right: 8,
              top: 8,
              bottom: MediaQuery.of(context).padding.bottom + 8,
            ),
            decoration: BoxDecoration(
              color: isDark ? AppColors.darkCard : Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 8,
                  offset: const Offset(0, -2),
                ),
              ],
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const Key('talkReplyField'),
                    controller: _replyController,
                    minLines: 1,
                    maxLines: 4,
                    decoration: InputDecoration(
                      hintText: 'Add to the discussion...',
                      hintStyle: TextStyle(
                        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
                        fontSize: 14,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(24),
                        borderSide: BorderSide(
                          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const Key('talkSendButton'),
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
    );
  }

  Widget _buildCommentTile(BuildContext context, LocalTalkComment comment) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Container(
      key: Key('talkComment_${comment.id}'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: comment.isMe
            ? AppColors.brand.withValues(alpha: isDark ? 0.15 : 0.08)
            : (isDark ? AppColors.darkCard : AppColors.lightSurface),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: comment.isMe
              ? AppColors.brand.withValues(alpha: 0.3)
              : (isDark ? AppColors.darkBorder : AppColors.lightBorder),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              InkWell(
                key: Key('talkCommentAuthor_${comment.id}'),
                onTap: () => openReporterProfile(context, ref, comment.authorId),
                borderRadius: BorderRadius.circular(6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: comment.isMe
                            ? AppColors.brand
                            : AppColors.brand.withValues(alpha: 0.2),
                        child: Text(
                          comment.authorName.substring(0, 1).toUpperCase(),
                          style: TextStyle(
                            color: comment.isMe ? Colors.white : AppColors.brand,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        comment.authorName,
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: comment.isMe ? AppColors.brand : null,
                        ),
                      ),
                    ],
                  ),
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
  }
}
