import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/router/app_router.dart';
import 'package:local_lens/core/router/route_paths.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/ward/presentation/screens/local_talk_detail_screen.dart';

class _TestSessionController extends SessionController {
  _TestSessionController(this.session);
  final Session? session;

  @override
  Session? build() => session;
}

void main() {
  testWidgets('Navigating to /talk/1 opens LocalTalkDetailScreen instead of redirecting to /feed',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => _TestSessionController(
            const Session(accessToken: 'token', userId: 1, isGuest: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Directly push talk detail route as LocalTalkCard does
    router.push(RoutePaths.localTalkDetailFor(1));
    await tester.pumpAndSettle();

    // MUST reach LocalTalkDetailScreen and NOT redirect back to /feed
    expect(find.byType(LocalTalkDetailScreen), findsOneWidget);
    expect(router.state.matchedLocation, '/talk/1');
  });

  testWidgets('Deep link locallens://talk/1 opens LocalTalkDetailScreen',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => _TestSessionController(
            const Session(accessToken: 'token', userId: 1, isGuest: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    router.go('locallens://talk/1');
    await tester.pumpAndSettle();

    expect(find.byType(LocalTalkDetailScreen), findsOneWidget);
    expect(router.state.matchedLocation, '/talk/1');
  });

  testWidgets('LocalTalkDetailScreen opened without initialPost is well-seeded with topic comments',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => _TestSessionController(
            const Session(accessToken: 'token', userId: 1, isGuest: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Navigate to post ID 1 (Low water pressure)
    router.go('/talk/1');
    await tester.pumpAndSettle();

    expect(find.byType(LocalTalkDetailScreen), findsOneWidget);
    // Post title from seeded data
    expect(
      find.text('Anyone else noticing low water pressure near Chakala metro?'),
      findsOneWidget,
    );
    // Discussion comments are well seeded
    expect(find.textContaining('Discussion'), findsOneWidget);
    expect(find.text('Farah Ansari'), findsOneWidget);
    expect(find.text('Rahul Kadam'), findsOneWidget);

    // Scroll down to see additional comments
    await tester.drag(find.byType(ListView), const Offset(0, -250));
    await tester.pumpAndSettle();
    expect(find.text('Meera Iyer'), findsOneWidget);
  });

  testWidgets('Bottom navigation bar removes text labels ("Home", "Reels", "Maps") to maximize app space',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => _TestSessionController(
            const Session(accessToken: 'token', userId: 1, isGuest: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    // Verify dock tab keys exist
    expect(find.byKey(const Key('dockTab0')), findsOneWidget);
    expect(find.byKey(const Key('dockTab1')), findsOneWidget);
    expect(find.byKey(const Key('createDockButton')), findsOneWidget);
    expect(find.byKey(const Key('dockTab2')), findsOneWidget);
    expect(find.byKey(const Key('dockTab3')), findsOneWidget);

    // Verify visual text labels inside the dock tabs are removed
    final dock0 = find.descendant(of: find.byKey(const Key('dockTab0')), matching: find.byType(Text));
    final dock1 = find.descendant(of: find.byKey(const Key('dockTab1')), matching: find.byType(Text));
    final dock2 = find.descendant(of: find.byKey(const Key('dockTab2')), matching: find.byType(Text));
    final dock3 = find.descendant(of: find.byKey(const Key('dockTab3')), matching: find.byType(Text));

    expect(dock0, findsNothing);
    expect(dock1, findsNothing);
    expect(dock2, findsNothing);
    expect(dock3, findsNothing);
  });

  testWidgets('Local Talk post and comment authors are clickable and navigate to profile',
      (tester) async {
    final container = ProviderContainer(
      overrides: [
        sessionProvider.overrideWith(
          () => _TestSessionController(
            const Session(accessToken: 'token', userId: 1, isGuest: false),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);

    final router = container.read(routerProvider);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();

    router.go('/talk/1');
    await tester.pumpAndSettle();

    // 1. Verify comment author tile is clickable
    expect(find.byKey(const Key('talkCommentAuthor_101')), findsOneWidget);
    await tester.tap(find.byKey(const Key('talkCommentAuthor_101')));
    await tester.pumpAndSettle();

    // Tapping Farah Ansari (authorId: 5) navigates to /users/5
    expect(router.state.matchedLocation, '/users/5');

    // Go back to talk detail
    router.go('/talk/1');
    await tester.pumpAndSettle();

    // 2. Verify post author header is clickable
    expect(find.byKey(const Key('talkDetailAuthor')), findsOneWidget);
    await tester.tap(find.byKey(const Key('talkDetailAuthor')));
    await tester.pumpAndSettle();

    // Tapping Asha Deshmukh (authorId: 3) navigates to /users/3
    expect(router.state.matchedLocation, '/users/3');
  });
}
