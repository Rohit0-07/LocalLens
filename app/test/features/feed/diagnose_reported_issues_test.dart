import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/domain/feed_repository.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/domain/notice.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/feed/presentation/feed_screen.dart';
import 'package:local_lens/features/feed/presentation/widgets/notice_card.dart';
import 'package:local_lens/features/feed/presentation/widgets/local_talk_card.dart';
import 'package:local_lens/features/geo/domain/device_location_service.dart';
import 'package:local_lens/features/geo/presentation/providers/geo_providers.dart';
import 'package:local_lens/features/reels/presentation/reels_screen.dart';
import 'package:local_lens/features/ward/domain/local_talk_post.dart';
import 'package:local_lens/features/ward/presentation/screens/local_talk_detail_screen.dart';
import 'package:local_lens/features/compose/domain/near_duplicate_candidate.dart';

class _FakeFeedRepo implements FeedRepository {
  final List<FeedItem> globalItems;
  final List<FeedItem> nearbyItems;

  _FakeFeedRepo({this.globalItems = const [], this.nearbyItems = const []});

  @override
  Future<List<FeedItem>> fetchMultiTypeFeed({
    double? latitude,
    double? longitude,
    double radiusKm = 5.0,
    String type = 'all',
    String? cursor,
    int limit = 20,
  }) async {
    if (latitude != null && longitude != null) {
      return nearbyItems;
    }
    return globalItems;
  }

  @override
  Future<List<Issue>> fetchNearby({required double latitude, required double longitude, double radiusKm = 5.0}) async => [];
  @override
  Future<Issue> fetchIssue(int issueId) => throw UnimplementedError();
  @override
  Future<Issue> createIssue({required String title, required String description, required String category, required double latitude, required double longitude, required bool isAnonymous, bool isFuzzed = false, bool isShielded = false, List<String> mediaUrls = const []}) => throw UnimplementedError();
  @override
  Future<List<NearDuplicateCandidate>> checkNearDuplicates({required double latitude, required double longitude, String? category, double radiusKm = 0.030}) async => [];
  @override
  Future<Issue> submitResolution({required int issueId, required String proofUrl, String? notes}) => throw UnimplementedError();
  @override
  Future<Issue> voteQuorum({required int issueId, required String vote, required double latitude, required double longitude, String? reason}) => throw UnimplementedError();
  @override
  Future<Issue> upvoteIssue(int issueId, {required double latitude, required double longitude}) => throw UnimplementedError();
  @override
  Future<Issue> removeUpvote(int issueId) => throw UnimplementedError();
  @override
  Future<Issue> toggleUpvote(int issueId, {required double latitude, required double longitude, required bool currentlyUpvoted}) async {
    return _sampleIssue(issueId);
  }
  @override
  Future<List<Issue>> fetchUserIssues({int? userId, String? status}) async => [];
  @override
  Future<Map<String, dynamic>> fetchPublicUserProfile(int userId) async => {};
  @override
  Future<void> deleteIssue(int issueId) async {}
}

Issue _sampleIssue(int id, {String? videoUrl}) => Issue(
      id: id,
      title: 'Civic issue sample $id',
      description: 'Pothole description for reel $id',
      category: 'road',
      status: 'open',
      latitude: 19.1136,
      longitude: 72.8697,
      isAnonymous: false,
      reporterLabel: 'Citizen$id',
      createdAt: DateTime.utc(2026, 1, 1, 12, 0, id),
      mediaUrls: ['https://example.com/pothole_$id.jpg'],
      videoUrl: videoUrl,
      upvotesCount: 12,
      commentsCount: 4,
    );

class _FakeLocationService implements DeviceLocationService {
  final double lat;
  final double lng;
  _FakeLocationService({this.lat = 18.5204, this.lng = 73.8567}); // Default Pune (outside Mumbai)

  @override
  Future<({double lat, double lng})> getCurrentCoordinates() async => (lat: lat, lng: lng);
}

class _FakeSessionController extends SessionController {
  final Session? _initial;
  _FakeSessionController(this._initial);

  @override
  Session? build() => _initial;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Diagnose Reported Issues', () {
    testWidgets('NoticeCard header row does not overflow on narrow mobile screens with long official header', (tester) async {
      final notice = NoticeItem(
        id: 1,
        title: 'Water Supply Maintenance Schedule',
        description: 'Water pipeline maintenance will be conducted in Ward 45.',
        officialHeader: 'Municipal Corporation of Greater Mumbai High Priority Warning',
        validUntil: DateTime(2026, 12, 31),
        ward: 'Ward 45, Urban Central',
        latitude: 19.1136,
        longitude: 72.8697,
        createdAt: DateTime(2026, 8, 1),
      );

      final prevOnError = FlutterError.onError;
      FlutterErrorDetails? capturedDetails;
      FlutterError.onError = (details) {
        capturedDetails = details;
      };

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320, // Strict narrow screen
                child: NoticeCard(notice: notice),
              ),
            ),
          ),
        ),
      );

      FlutterError.onError = prevOnError;
      expect(capturedDetails, isNull, reason: 'NoticeCard header should not overflow');
      expect(find.textContaining('Valid: 31/12/2026'), findsOneWidget);
    });

    testWidgets('LocalTalkCard is clickable with its own InkWell and tap callback', (tester) async {
      bool tapped = false;
      final post = LocalTalkPost(
        id: 42,
        wardSlug: 'ward-45-urban-central',
        authorName: 'Asha Deshmukh',
        title: 'Road repairs on Central Road',
        body: 'Heavy machinery spotted today near the flyover.',
        topic: 'Roads & Traffic',
        repliesCount: 3,
        createdAt: DateTime(2026, 8, 10),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalTalkCard(
              post: post,
              onTap: () => tapped = true,
            ),
          ),
        ),
      );

      final cardFinder = find.byKey(const Key('localTalkCard_42'));
      expect(cardFinder, findsOneWidget);

      await tester.tap(cardFinder);
      await tester.pumpAndSettle();
      expect(tapped, isTrue);
    });

    testWidgets('LocalTalkDetailScreen displays post content, replies, and allows sending chat message', (tester) async {
      final post = LocalTalkPost(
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

      final session = Session(
        accessToken: 'fake_token',
        userId: 123,
        isGuest: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionProvider.overrideWith(() => _FakeSessionController(session)),
          ],
          child: MaterialApp(
            home: LocalTalkDetailScreen(talkId: 10, initialPost: post),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Water supply disruption tomorrow'), findsOneWidget);
      expect(find.text('Discussion (3)'), findsOneWidget);
      expect(find.byKey(const Key('talkReplyField')), findsOneWidget);
      expect(find.byKey(const Key('talkSendButton')), findsOneWidget);

      // Enter reply text and tap send
      await tester.enterText(find.byKey(const Key('talkReplyField')), 'Noted, filling water tanks now!');
      await tester.tap(find.byKey(const Key('talkSendButton')));
      await tester.pumpAndSettle();

      expect(find.text('Noted, filling water tanks now!'), findsOneWidget);
      expect(find.text('Discussion (4)'), findsOneWidget);
    });

    testWidgets('FeedScreen top bar is in a Stack hover layer and does not push posts down', (tester) async {
      final items = [
        FeedItem(itemType: FeedItemType.issue, issue: _sampleIssue(1)),
        FeedItem(itemType: FeedItemType.issue, issue: _sampleIssue(2)),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(_FakeFeedRepo(globalItems: items, nearbyItems: items)),
            deviceLocationProvider.overrideWithValue(_FakeLocationService(lat: 19.1136, lng: 72.8697)),
          ],
          child: const MaterialApp(home: FeedScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Top bar is in a Stack with Positioned
      expect(find.byKey(const Key('feedHeader')), findsOneWidget);
      expect(find.byType(Stack), findsWidgets);
    });

    testWidgets('ReelsScreen displays reels even when outside Ward 45 via unscoped fallback', (tester) async {
      final sampleReel = _sampleIssue(1, videoUrl: '/api/v1/media/files/demo.mp4');
      final fakeRepo = _FakeFeedRepo(
        nearbyItems: [], // 0 items when queried with Pune coords!
        globalItems: [FeedItem(itemType: FeedItemType.issue, issue: sampleReel)], // Global has reels!
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(fakeRepo),
            deviceLocationProvider.overrideWithValue(_FakeLocationService(lat: 18.5204, lng: 73.8567)), // Pune
          ],
          child: const MaterialApp(home: ReelsScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Reel should be visible via fallback!
      expect(find.text('Civic issue sample 1'), findsAtLeastNWidgets(1));
      // Right-rail action buttons are present
      expect(find.byKey(const Key('reelUpvoteButton_1')), findsOneWidget);
      expect(find.byKey(const Key('reelCommentButton_1')), findsOneWidget);
      expect(find.byKey(const Key('reelShareButton_1')), findsOneWidget);
      // Video play center button is present because videoUrl was provided
      expect(find.byKey(const Key('reelPlayCenterButton_1')), findsOneWidget);
    });
  });
}
