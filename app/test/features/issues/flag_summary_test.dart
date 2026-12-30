import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/network/api_client.dart';
import 'package:local_lens/core/network/api_exceptions.dart';
import 'package:local_lens/core/network/network_providers.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';
import 'package:local_lens/features/feed/presentation/widgets/issue_card.dart';
import 'package:local_lens/features/feed/presentation/widgets/win_card.dart';
import 'package:local_lens/features/issues/presentation/providers/flag_issue_provider.dart';

class _Accounts extends SessionController {
  @override
  Session build() => const Session(accessToken: 'first', userId: 1);
  void guest() => state = const Session(
    accessToken: 'guest',
    userId: 'guest:1',
    isGuest: true,
  );
  void switchAccount() =>
      state = const Session(accessToken: 'second', userId: 2);
}

class _Client extends ApiClient {
  _Client() : super(baseUrl: 'http://test', accessTokenProvider: () => null);

  late final submitted = Completer<Map<String, dynamic>>();
  int calls = 0;
  int reads = 0;
  bool duplicate = false;

  @override
  Future<dynamic> postJson(
    String path, {
    Object? body,
    bool expectNoContent = false,
  }) async {
    calls++;
    expect(path, '/issues/17/flag');
    if (duplicate) {
      throw ApiServerException(
        statusCode: 409,
        code: 'duplicate_flag',
        message: 'duplicate',
      );
    }
    return submitted.future;
  }

  @override
  Future<dynamic> getJson(String path, {Map<String, dynamic>? query}) async {
    // The win's existing comment counter reads its thread separately.
    if (path == '/issues/17/comments') return [];
    expect(path, '/feed');
    reads++;
    return [
      for (final type in ['issue', 'win'])
        {
          'item_type': type,
          'id': type == 'win' ? 28 : 17,
          'issue_id': 17,
          'title': 'Drain',
          'description': 'Blocked',
          'category': 'road',
          'status': 'open',
          'is_anonymous': false,
          'reporter_label': 'Local',
          'latitude': 19.0,
          'longitude': 72.0,
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'flag_summary': {
            'counts': {'spam': 2, 'fake_report': 1},
            'has_flagged': duplicate,
          },
        },
    ];
  }
}

void main() {
  late _Client client;
  late _Accounts accounts;
  late ProviderContainer container;

  setUp(() {
    client = _Client();
    accounts = _Accounts();
    container = ProviderContainer(
      overrides: [
        apiClientProvider.overrideWithValue(client),
        sessionProvider.overrideWith(() => accounts),
      ],
    );
  });
  tearDown(() => container.dispose());

  Future<void> showCard(WidgetTester tester, {bool win = false}) async {
    final items = await container.read(multiTypeFeedProvider.future);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: win
                  ? WinCard(win: items.last.win!)
                  : IssueCard(issue: items.first.issue!),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openFlag(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('issueCardOverflow_17')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('flagIssueOption_17')));
    await tester.pumpAndSettle();
  }

  testWidgets('guest can view the breakdown without signing in', (
    tester,
  ) async {
    container.read(sessionProvider);
    accounts.guest();
    await showCard(tester);
    await tester.tap(find.text('3 · Flag reasons'));
    await tester.pumpAndSettle();
    expect(find.text('Spam'), findsOneWidget);
    expect(find.text('Fake report'), findsOneWidget);
    expect(client.calls, 0);
    expect(client.reads, 1);
  });

  testWidgets(
    'public breakdown is local, rapid submit counts once and updates the win too',
    (tester) async {
      await showCard(tester);
      await tester.tap(find.text('3 · Flag reasons'));
      await tester.pumpAndSettle();
      expect(find.text('Spam'), findsOneWidget);
      expect(find.text('Fake report'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(client.reads, 1);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await openFlag(tester);
      await tester.enterText(
        find.byKey(const Key('flagDetailsInput')),
        'private text',
      );
      final submit = find.byKey(const Key('submitFlagButton'));
      await tester.tap(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(client.calls, 1);
      client.submitted.complete({
        'details': 'private text',
        'flag_summary': {
          'counts': {'spam': 3, 'fake_report': 1},
          'has_flagged': true,
        },
      });
      await tester.pumpAndSettle();
      expect(container.read(flagIssueNotifierProvider)[17]?.total, 4);
      expect(find.text('4 · Flag reasons'), findsOneWidget);
      expect(find.text('private text'), findsNothing);
      await showCard(tester, win: true);
      expect(container.read(flagIssueNotifierProvider)[17]?.total, 4);
      expect(find.text('4 · Flag reasons'), findsOneWidget);
      await tester.tap(find.byKey(const Key('winCardOverflow_28')));
      await tester.pumpAndSettle();
      expect(find.text('Already flagged'), findsOneWidget);
      expect(
        tester
            .widget<PopupMenuItem<String>>(
              find.byKey(const Key('flagIssueOption_17')),
            )
            .enabled,
        isFalse,
      );
      expect(client.reads, 1);
    },
  );

  testWidgets(
    'a duplicate refreshes the real totals without adding a local vote',
    (tester) async {
      await showCard(tester);
      await openFlag(tester);
      client.duplicate = true;
      await tester.tap(find.byKey(const Key('submitFlagButton')));
      await tester.pumpAndSettle();
      expect(find.text('Already flagged'), findsOneWidget);
      expect(find.text('3 · Flag reasons'), findsOneWidget);
      expect(client.reads, 2);
    },
  );

  test(
    'switching accounts discards late responses and reloads viewer state',
    () async {
      client.duplicate = true;
      final old = await container.read(multiTypeFeedProvider.future);
      expect(old.first.flagSummary.hasFlagged, isTrue);
      client.duplicate = false;
      final stale = container
          .read(flagIssueNotifierProvider.notifier)
          .submitFlag(17, 'spam', '');
      accounts.switchAccount();
      final fresh = await container.read(multiTypeFeedProvider.future);
      expect(fresh.first.flagSummary.hasFlagged, isFalse);
      client.submitted.complete({
        'flag_summary': {'has_flagged': true},
      });
      await stale;
      expect(container.read(flagIssueNotifierProvider), isEmpty);
    },
  );

  test('a different viewer never sees private or unrecognized categories', () {
    final item = FeedItem.fromJson({
      'item_type': 'win',
      'id': 3,
      'latitude': 19.0,
      'longitude': 72.0,
      'issue_id': 17,
      'flag_summary': {
        'counts': {'pii': 1, 'private notes': 4},
      },
    });
    expect(item.flagSummary.counts, {'pii': 1});
    expect(item.flagSummary.hasFlagged, isFalse);
  });
}
