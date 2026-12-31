import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_lens/features/compose/domain/near_duplicate_candidate.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/domain/feed_repository.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/feed/presentation/feed_screen.dart';
import 'package:local_lens/features/feed/presentation/widgets/issue_card.dart';
import 'package:local_lens/features/geo/domain/device_location_service.dart';
import 'package:local_lens/features/geo/presentation/providers/geo_providers.dart';

Issue _issue(int id) => Issue(
      id: id,
      title: 'Feed issue $id',
      description: 'desc $id',
      category: 'road',
      status: 'open',
      latitude: 19.1136,
      longitude: 72.8697,
      isAnonymous: false,
      reporterLabel: 'tester',
      createdAt: DateTime.utc(2026, 1, 1, 12, 0, id),
    );

class _FakeLocation implements DeviceLocationService {
  @override
  Future<({double lat, double lng})> getCurrentCoordinates() async => (lat: 19.1136, lng: 72.8697);
}

class _FakeFeedRepository implements FeedRepository {
  int fetchCount = 0;

  final List<FeedItem> items = List.generate(
    5,
    (i) => FeedItem(itemType: FeedItemType.issue, issue: _issue(i + 1)),
  );

  @override
  Future<List<FeedItem>> fetchMultiTypeFeed({
    double? latitude,
    double? longitude,
    double radiusKm = 5.0,
    String type = 'all',
    String? cursor,
    int limit = 20,
  }) async {
    fetchCount++;
    return items;
  }
  @override
  Future<List<Issue>> fetchNearby({required double latitude, required double longitude, double radiusKm = 5.0}) async => [];
  @override
  Future<Issue> fetchIssue(int issueId) => throw UnimplementedError();
  @override
  Future<Issue> createIssue({required String title, required String description, required String category, required double latitude, required double longitude, required bool isAnonymous, bool isFuzzed = false, bool isShielded = false, String? clientDraftId, List<String> mediaUrls = const []}) => throw UnimplementedError();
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
  Future<Issue> toggleUpvote(int issueId, {required double latitude, required double longitude, required bool currentlyUpvoted}) => throw UnimplementedError();
  @override
  Future<List<Issue>> fetchUserIssues({int? userId, String? status}) async => [];
  @override
  Future<Map<String, dynamic>> fetchPublicUserProfile(int userId) async => {};
  @override
  Future<void> deleteIssue(int issueId) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<_FakeFeedRepository> pumpHome(WidgetTester tester, {bool empty = false}) async {
    final repository = _FakeFeedRepository();
    if (empty) repository.items.clear();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          feedRepositoryProvider.overrideWithValue(repository),
          deviceLocationProvider.overrideWithValue(_FakeLocation()),
        ],
        child: const MaterialApp(home: FeedScreen()),
      ),
    );
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('header and first card follow a short drag together', (tester) async {
    await pumpHome(tester);
    final title = find.byKey(const Key('feedTitleTap'));
    final card = find.byType(IssueCard).first;
    final startTitle = tester.getTopLeft(title).dy;
    final startCard = tester.getTopLeft(card).dy;
    final drag = await tester.startGesture(const Offset(300, 420));
    await drag.moveBy(const Offset(0, -32));
    await tester.pump();
    await drag.moveBy(const Offset(0, -24));
    await tester.pump(const Duration(milliseconds: 16));
    final cardShift = startCard - tester.getTopLeft(card).dy;
    final titleShift = startTitle - tester.getTopLeft(title).dy;
    expect(cardShift, greaterThan(0));
    expect(titleShift, closeTo(cardShift, 1));
    await drag.up();
    await tester.pumpAndSettle();
  });

  testWidgets('compact header fits a small phone and keeps its actions', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repository = await pumpHome(tester, empty: true);

    final header = find.byKey(const Key('feedHeader'));
    expect(tester.getSize(header).height, lessThanOrEqualTo(108));
    expect(find.byKey(const Key('feedTitleTap')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('feedAreaLabel')), findsOneWidget);
    expect(find.byKey(const Key('feedNotificationButton')).hitTestable(), findsOneWidget);
    expect(find.byKey(const Key('feedScopeChip_all')).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.drag(find.byKey(const Key('homeFeedScroll')), const Offset(0, 320));
    await tester.pumpAndSettle();
    expect(repository.fetchCount, 2);
  });

  testWidgets('scrolling the filter row leaves the header in place', (tester) async {
    await pumpHome(tester);
    final header = find.byKey(const Key('feedHeader'));
    final initialPosition = tester.getTopLeft(header);
    await tester.drag(
      find.byKey(const Key('feedFilterChip_all')),
      const Offset(-240, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(header), initialPosition);
    expect(find.byKey(const Key('feedFilterChip_local_talk')).hitTestable(), findsOneWidget);
  });

  testWidgets('header returns on a short reverse drag away from the top', (tester) async {
    await pumpHome(tester);
    final title = find.byKey(const Key('feedTitleTap')).hitTestable();
    final scroll = find.byKey(const Key('homeFeedScroll'));
    expect(title, findsOneWidget);

    await tester.drag(scroll, const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(title, findsNothing);

    final drag = await tester.startGesture(tester.getCenter(scroll));
    await drag.moveBy(const Offset(0, 44));
    await tester.pump();
    final card = find.byKey(const Key('issueCard_2'));
    final position = tester.getTopLeft(card);
    await drag.up();
    await tester.pumpAndSettle();
    expect(title, findsOneWidget);
    expect(tester.getTopLeft(find.byKey(const Key('feedHeader'))).dy, 0);
    expect(tester.getTopLeft(card), position);
  });
}
