import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/geo/domain/device_location_service.dart';
import 'package:local_lens/features/geo/presentation/providers/geo_providers.dart';
import 'package:local_lens/features/issue_detail/data/issue_detail_api.dart';
import 'package:local_lens/features/issue_detail/presentation/issue_detail_screen.dart';
import 'package:local_lens/features/issue_detail/presentation/widgets/audit_timeline_card.dart';
import 'package:local_lens/features/issue_detail/presentation/widgets/comments_section.dart';
import 'package:local_lens/features/issue_detail/presentation/widgets/official_response_card.dart';
import 'package:local_lens/features/reels/presentation/reels_screen.dart';
import 'package:local_lens/features/rep_dashboard/domain/official_response.dart';

import '../../helpers.dart';

class _FakeIssueDetailApi implements IssueDetailApi {
  @override
  Future<List<Comment>> getComments(int issueId) async => [];

  @override
  Future<Comment> postComment(int issueId, String content,
      {dynamic parentId}) async {
    return Comment(
      id: 1,
      issueId: issueId,
      anonId: 'anon_1',
      content: content,
      createdAt: DateTime.now(),
      isAuthor: true,
    );
  }

  @override
  Future<void> deleteComment(int issueId, dynamic commentId) async {}

  @override
  Future<dynamic> getTimeline(int issueId) async => null;

  @override
  Future<void> reportWrongAssignment({
    required int issueId,
    String? suggestedWard,
    String? suggestedCategory,
    String? reason,
  }) async {}
}

class _FakeLocation implements DeviceLocationService {
  @override
  Future<({double lat, double lng})> getCurrentCoordinates() async =>
      (lat: 19.1136, lng: 72.8697);
}

class _FakeReelsRepository extends FakeFeedRepository {
  _FakeReelsRepository({super.issues});

  @override
  Future<List<FeedItem>> fetchMultiTypeFeed({
    double? latitude,
    double? longitude,
    double radiusKm = 5.0,
    String type = 'all',
    String? cursor,
    int limit = 20,
  }) async {
    return issues.map((i) => FeedItem(itemType: FeedItemType.issue, issue: i)).toList();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DetailPage Rework - Top Comment Button', () {
    testWidgets('topCommentButton opens comment bottom sheet hover card', (tester) async {
      final sampleIssue = buildIssue(
        id: 701,
        title: 'Broken water pipe flooding street',
        status: 'open',
      );
      final fakeFeed = FakeFeedRepository(issues: [sampleIssue]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(feedRepository: fakeFeed),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: const MaterialApp(
            home: IssueDetailScreen(issueId: 701),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Top comment button is present next to upvote button
      final commentBtnFinder = find.byKey(const Key('topCommentButton_701'));
      expect(commentBtnFinder, findsOneWidget);

      // Tap top comment button -> opens comments bottom sheet hover card
      await tester.tap(commentBtnFinder);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closeCommentsSheetButton')), findsOneWidget);
      expect(find.byType(CommentsSection), findsAtLeastNWidgets(1));

      // Close bottom sheet
      await tester.tap(find.byKey(const Key('closeCommentsSheetButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closeCommentsSheetButton')), findsNothing);
    });
  });

  group('DetailPage Rework - Reels Comment Hover Card', () {
    testWidgets('reelCommentButton opens modal bottom sheet without pushing full page', (tester) async {
      final reelIssue = Issue(
        id: 801,
        title: 'Garbage dump near bus stop',
        description: 'Large waste accumulation',
        category: 'waste',
        status: 'open',
        latitude: 19.1136,
        longitude: 72.8697,
        isAnonymous: false,
        reporterLabel: 'CitizenTester',
        createdAt: DateTime.utc(2026, 8, 1, 10),
        mediaUrls: ['https://example.com/waste.jpg'],
        commentsCount: 5,
      );

      final fakeRepo = _FakeReelsRepository(issues: [reelIssue]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            feedRepositoryProvider.overrideWithValue(fakeRepo),
            deviceLocationProvider.overrideWithValue(_FakeLocation()),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: const MaterialApp(
            home: ReelsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final reelCommentBtn = find.byKey(const Key('reelCommentButton_801'));
      expect(reelCommentBtn, findsOneWidget);

      // Tapping reelCommentButton opens comments bottom sheet hover card
      await tester.tap(reelCommentBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closeCommentsSheetButton')), findsOneWidget);
      expect(find.byType(CommentsSection), findsOneWidget);

      // Closing sheet restores ReelsScreen view
      await tester.tap(find.byKey(const Key('closeCommentsSheetButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('closeCommentsSheetButton')), findsNothing);
      expect(find.byKey(const Key('reelCommentButton_801')), findsOneWidget);
    });
  });

  group('DetailPage Rework - Clickable Representative Profiles', () {
    testWidgets('officialResponseAuthor navigates to /users/:userId on OfficialResponseCard', (tester) async {
      const responseWithUser = OfficialResponse(
        id: 'resp_42',
        issueId: 901,
        representativeId: 'rep_councilor_1',
        officialName: 'Hon. Priya Nair',
        title: 'Ward Councilor',
        ward: 'Ward 45, Urban Central',
        message: 'Sanitation team has been alerted for clean up.',
        userId: 88,
      );

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => const Scaffold(
              body: OfficialResponseCard(response: responseWithUser),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (context, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final repAuthorFinder = find.byKey(const Key('officialResponseAuthor_resp_42'));
      expect(repAuthorFinder, findsOneWidget);
      expect(find.text('Hon. Priya Nair'), findsOneWidget);

      await tester.tap(repAuthorFinder);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/88');
      expect(find.text('User Profile: 88'), findsOneWidget);
    });

    testWidgets('timelineRepProfileLink navigates to /users/:userId on AuditTimelineCard', (tester) async {
      final issue = buildIssue(
        id: 902,
        title: 'Pothole on Main Road',
        status: 'under_review',
      );

      const officialRepResponse = OfficialResponse(
        id: 'resp_99',
        issueId: 902,
        representativeId: 'rep_99',
        officialName: 'Hon. Rajesh Kadam',
        title: 'Executive Engineer',
        ward: 'Ward 45',
        message: 'Inspecting the site tomorrow morning.',
        userId: 77,
      );

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                child: AuditTimelineCard(
                  issue: issue,
                  officialResponses: const [officialRepResponse],
                ),
              ),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (_, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final linkFinder = find.byKey(const Key('timelineRepProfileLink'));
      expect(linkFinder, findsOneWidget);

      await tester.tap(linkFinder);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/77');
      expect(find.text('User Profile: 77'), findsOneWidget);
    });
  });

  group('DetailPage Rework - Visual Lifecycle Progress Tracker', () {
    testWidgets('renders all 4 stages (Reported, Acknowledged, In Progress, Resolved) on open issue', (tester) async {
      final openIssue = buildIssue(
        id: 903,
        title: 'Streetlight pole tilted',
        status: 'open',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AuditTimelineCard(issue: openIssue),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Lifecycle Progress Tracker is rendered
      expect(find.byKey(const Key('lifecycleProgressTracker')), findsOneWidget);

      // All 4 stages are visually present
      expect(find.byKey(const Key('lifecycle_stage_0')), findsOneWidget);
      expect(find.text('Reported'), findsAtLeastNWidgets(1));

      expect(find.byKey(const Key('lifecycle_stage_1')), findsOneWidget);
      expect(find.text('Acknowledged'), findsAtLeastNWidgets(1));

      expect(find.byKey(const Key('lifecycle_stage_2')), findsOneWidget);
      expect(find.text('In Progress'), findsAtLeastNWidgets(1));

      expect(find.byKey(const Key('lifecycle_stage_3')), findsOneWidget);
      expect(find.text('Resolved'), findsAtLeastNWidgets(1));
    });

    testWidgets('renders all 4 stages with resolved status on resolved issue', (tester) async {
      final resolvedIssue = buildIssue(
        id: 904,
        title: 'Streetlight pole straightened',
        status: 'resolved',
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: AuditTimelineCard(issue: resolvedIssue),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('lifecycleProgressTracker')), findsOneWidget);
      expect(find.text('Reported'), findsAtLeastNWidgets(1));
      expect(find.text('Acknowledged'), findsAtLeastNWidgets(1));
      expect(find.text('In Progress'), findsAtLeastNWidgets(1));
      expect(find.text('Resolved'), findsAtLeastNWidgets(1));
    });
  });

  group('DetailPage Rework - Clickable Resolver Profile Links', () {
    testWidgets('resolverProfileLink navigates to /users/:userId on IssueDetailScreen', (tester) async {
      final sampleResolvedIssue = Issue(
        id: 950,
        title: 'Cleaned up street waste',
        description: 'Piles of street waste cleared by councilor team',
        category: 'waste',
        status: 'resolved',
        latitude: 19.1136,
        longitude: 72.8697,
        isAnonymous: false,
        reporterLabel: 'Citizen',
        createdAt: DateTime.utc(2026, 8, 1, 10),
        resolvedBy: 'Hon. Meera Iyer',
        resolutionType: 'official',
        assignedRepresentative: const AssignedAuthority(
          id: '1',
          userId: 2,
          officialName: 'Hon. Meera Iyer',
          title: 'Ward Councilor',
          ward: 'Ward 45, Urban Central',
        ),
      );
      final fakeFeed = FakeFeedRepository(issues: [sampleResolvedIssue]);

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/issues/950',
        routes: [
          GoRoute(
            path: '/issues/:id',
            builder: (context, state) => IssueDetailScreen(
              issueId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (context, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(feedRepository: fakeFeed),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      final resolverLink = find.byKey(const Key('resolverProfileLink'));
      await tester.scrollUntilVisible(resolverLink, 300);
      expect(resolverLink, findsOneWidget);
      expect(
        find.descendant(
          of: resolverLink,
          matching: find.text('Hon. Meera Iyer'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: resolverLink,
          matching: find.text('Official Authority'),
        ),
        findsOneWidget,
      );

      await tester.tap(resolverLink);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/2');
      expect(find.text('User Profile: 2'), findsOneWidget);
    });

    testWidgets('timelineResolvedResolverLink navigates to /users/:userId on AuditTimelineCard', (tester) async {
      final sampleResolvedIssue = Issue(
        id: 951,
        title: 'Repaired water pipe',
        description: 'Broken pipeline fixed',
        category: 'water',
        status: 'resolved',
        latitude: 19.1136,
        longitude: 72.8697,
        isAnonymous: false,
        reporterLabel: 'Citizen',
        createdAt: DateTime.utc(2026, 8, 1, 10),
        resolvedBy: 'Hon. Rajesh Shinde',
        resolutionType: 'official',
        resolutionProof: 'https://example.com/proof.jpg',
        assignedRepresentative: const AssignedAuthority(
          id: '2',
          userId: 9,
          officialName: 'Hon. Rajesh Shinde',
          title: 'Ward Councilor',
          ward: 'Ward 18, West Suburban',
        ),
      );

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                child: AuditTimelineCard(issue: sampleResolvedIssue),
              ),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (context, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final resolvedResolverLink = find.byKey(const Key('timelineResolvedResolverLink'));
      await tester.ensureVisible(resolvedResolverLink);
      await tester.pumpAndSettle();
      expect(resolvedResolverLink, findsOneWidget);

      await tester.tap(resolvedResolverLink);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/9');
      expect(find.text('User Profile: 9'), findsOneWidget);
    });

    testWidgets('timelineResolutionProofResolverLink navigates to /users/:userId on AuditTimelineCard', (tester) async {
      final sampleResolvedIssue = Issue(
        id: 952,
        title: 'Repaired water pipe',
        description: 'Broken pipeline fixed',
        category: 'water',
        status: 'resolved',
        latitude: 19.1136,
        longitude: 72.8697,
        isAnonymous: false,
        reporterLabel: 'Citizen',
        createdAt: DateTime.utc(2026, 8, 1, 10),
        resolvedBy: 'Hon. Rajesh Shinde',
        resolutionType: 'official',
        resolutionProof: 'https://example.com/proof.jpg',
        assignedRepresentative: const AssignedAuthority(
          id: '2',
          userId: 9,
          officialName: 'Hon. Rajesh Shinde',
          title: 'Ward Councilor',
          ward: 'Ward 18, West Suburban',
        ),
      );

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (context, state) => Scaffold(
              body: SingleChildScrollView(
                child: AuditTimelineCard(issue: sampleResolvedIssue),
              ),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (context, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      final proofResolverLink = find.byKey(const Key('timelineResolutionProofResolverLink'));
      expect(proofResolverLink, findsOneWidget);

      await tester.tap(proofResolverLink);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/9');
      expect(find.text('User Profile: 9'), findsOneWidget);
    });

    testWidgets('community win resolverProfileLink navigates to citizen /users/:reporterId', (tester) async {
      final communityWinIssue = Issue(
        id: 955,
        title: 'Water tanker pipe cleared by neighborhood',
        description: 'Slush cleaned and tanker restored by residents',
        category: 'water',
        status: 'resolved',
        latitude: 19.1136,
        longitude: 72.8697,
        isAnonymous: false,
        reporterId: 3,
        reporterLabel: 'Asha Deshmukh',
        createdAt: DateTime.utc(2026, 8, 1, 10),
        resolvedBy: 'Asha Deshmukh',
        resolutionType: 'community',
        assignedRepresentative: const AssignedAuthority(
          id: '1',
          userId: 2,
          officialName: 'Hon. Meera Iyer',
          title: 'Ward Councilor',
          ward: 'Ward 45, Urban Central',
        ),
      );
      final fakeFeed = FakeFeedRepository(issues: [communityWinIssue]);

      String? pushedRoute;
      final router = GoRouter(
        initialLocation: '/issues/955',
        routes: [
          GoRoute(
            path: '/issues/:id',
            builder: (context, state) => IssueDetailScreen(
              issueId: int.parse(state.pathParameters['id']!),
            ),
          ),
          GoRoute(
            path: '/users/:id',
            builder: (context, state) {
              pushedRoute = state.matchedLocation;
              return Scaffold(
                body: Text('User Profile: ${state.pathParameters['id']}'),
              );
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(feedRepository: fakeFeed),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      final resolverLink = find.byKey(const Key('resolverProfileLink'));
      await tester.scrollUntilVisible(resolverLink, 300);
      expect(resolverLink, findsOneWidget);
      expect(find.text('Asha Deshmukh'), findsOneWidget);
      expect(find.text('Civic Resolver'), findsOneWidget);

      await tester.tap(resolverLink);
      await tester.pumpAndSettle();

      expect(pushedRoute, '/users/3');
      expect(find.text('User Profile: 3'), findsOneWidget);
    });
  });

  group('DetailPage Rework - Ward Overflow & Duplicate Removal', () {
    testWidgets('header ward does not overflow on narrow screen and duplicate ward chip is removed', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final longWardIssue = Issue(
        id: 956,
        title: 'Streetlight completely dark',
        description: 'Pole lamp blown out',
        category: 'lighting',
        status: 'open',
        latitude: 19.1136,
        longitude: 72.8697,
        ward: 'Ward 45, Urban Central Extended North Metro Zone',
        isAnonymous: false,
        reporterLabel: 'Citizen With Very Long Name Indeed',
        createdAt: DateTime.utc(2026, 8, 1, 10),
      );
      final fakeFeed = FakeFeedRepository(issues: [longWardIssue]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(feedRepository: fakeFeed),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: const MaterialApp(
            home: IssueDetailScreen(issueId: 956),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('issueDetailWardLink_956')), findsOneWidget);

      // Redundant ActionChip ward tag is removed
      expect(find.byKey(const Key('issueDetailWardTag_956')), findsNothing);

      // Category chip is still present
      expect(find.text('LIGHTING'), findsOneWidget);
    });

    testWidgets('AssignedAuthorityCard does not overflow with Street Lighting category on narrow screen', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final lightingIssue = Issue(
        id: 957,
        title: 'Streetlight completely dark',
        description: 'Pole lamp blown out',
        category: 'lighting',
        status: 'open',
        latitude: 19.1136,
        longitude: 72.8697,
        ward: 'Ward 45, Urban Central Extended Suburb Zone',
        isAnonymous: false,
        reporterLabel: 'Citizen',
        createdAt: DateTime.utc(2026, 8, 1, 10),
      );
      final fakeFeed = FakeFeedRepository(issues: [lightingIssue]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(feedRepository: fakeFeed),
            issueDetailApiProvider.overrideWithValue(_FakeIssueDetailApi()),
          ],
          child: const MaterialApp(
            home: IssueDetailScreen(issueId: 957),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final authorityCard = find.byKey(const Key('assigned_authority_card'));
      await tester.scrollUntilVisible(authorityCard, 300);
      expect(authorityCard, findsOneWidget);

      expect(tester.takeException(), isNull);
      expect(find.text('Street Lighting'), findsOneWidget);
      expect(find.byKey(const Key('report_wrong_ward_button')), findsOneWidget);
    });
  });
}
