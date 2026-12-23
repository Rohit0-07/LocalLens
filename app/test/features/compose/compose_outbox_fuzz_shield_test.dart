import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/storage/local_store.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/compose/data/media_service.dart';
import 'package:local_lens/features/compose/data/offline_outbox_queue.dart';
import 'package:local_lens/features/compose/domain/compose_draft.dart';
import 'package:local_lens/features/compose/presentation/compose_providers.dart';
import 'package:local_lens/features/compose/presentation/compose_screen.dart';
import 'package:local_lens/features/outbox/presentation/outbox_screen.dart';

import '../../helpers.dart';

const _owner = Session(accessToken: 'owner-token', userId: 1);

class MemoryLocalStore implements LocalStore {
  final Map<String, String> _storage = {};
  Session? _session = _owner;

  @override
  String? getString(String key) => _storage[key];

  @override
  Future<void> setString(String key, String value) async {
    _storage[key] = value;
  }

  @override
  Future<void> clearDraft() async => _storage.remove('current_draft');

  @override
  Future<void> clearSession() async => _session = null;

  @override
  Future<void> init() async {}

  @override
  String? loadDraft() => _storage['current_draft'];

  @override
  String? loadOutbox() => _storage['pending_outbox'];

  @override
  String? restoreAccessToken() => _session?.accessToken;

  @override
  String? restoreUserId() => _session?.userId.toString();

  @override
  Future<void> saveDraft(String json) async => _storage['current_draft'] = json;

  @override
  Future<void> saveOutbox(String json) async => _storage['pending_outbox'] = json;

  @override
  Future<void> saveSession({required String accessToken, required Object userId}) async {
    _session = Session(accessToken: accessToken, userId: userId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Compose Fuzz & Shield Mode and Offline Outbox Queue', () {
    test('OfflineOutboxQueue enqueues and flushes pending drafts', () async {
      final fakeRepo = FakeFeedRepository();
      final store = MemoryLocalStore();
      final fakeMediaService = FakeMediaService();
      final outbox = OfflineOutboxQueue(
        store,
        fakeRepo,
        fakeMediaService,
        session: _owner,
        apiBaseUrl: 'https://api.example.test/api/v1',
        isSessionCurrent: () => true,
      );

      const draft = ComposeDraft(
        title: 'Broken streetlight at corner',
        description: 'Dark area at night',
        category: 'lighting',
        isAnonymous: true,
        isFuzzed: true,
        isShielded: true,
      );

      await outbox.enqueue(draft);
      final pending = outbox.getPendingQueue();
      expect(pending.length, 1);
      expect(pending.first.title, 'Broken streetlight at corner');
      expect(pending.first.isFuzzed, isTrue);
      expect(pending.first.isShielded, isTrue);

      final flushedCount = await outbox.flush();
      expect(flushedCount, 1);
      expect(outbox.getPendingQueue(), isEmpty);
    });

    testWidgets('a stale delete callback cannot affect the new account', (tester) async {
      final container = ProviderContainer(overrides: [
        localStoreProvider.overrideWithValue(MemoryLocalStore()),
        mediaServiceProvider.overrideWithValue(FakeMediaService()),
        ...mockOverrides(feedRepository: FakeFeedRepository()),
      ]);
      addTearDown(container.dispose);
      final outbox = container.read(offlineOutboxProvider);
      await outbox.enqueue(const ComposeDraft(id: 'a', title: 'First account report'));
      await tester.pumpWidget(UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: OutboxScreen()),
      ));
      final delete = tester.widget<IconButton>(
        find.byKey(const Key('outboxDelete_First account report')),
      ).onPressed!;

      final sessions = container.read(sessionProvider.notifier);
      await sessions.signIn(const Session(accessToken: 'other-token', userId: 2));
      final current = container.read(offlineOutboxProvider);
      await current.enqueue(const ComposeDraft(id: 'b', title: 'Second account report'));
      delete();
      await tester.pumpAndSettle();

      expect(find.text('First account report'), findsNothing);
      expect(find.text('Second account report'), findsOneWidget);
      await sessions.signIn(_owner);
      expect(container.read(offlineOutboxProvider).pendingCount, 1);
    });

    testWidgets('ComposeScreen renders Fuzz, Shield, and Near-Duplicate buttons',
        (tester) async {
      final fakeAuth = FakeAuthRepository();
      final fakeFeed = FakeFeedRepository();

      await tester.pumpWidget(
        ProviderScope(
          overrides: mockOverrides(
            authRepository: fakeAuth,
            feedRepository: fakeFeed,
          ),
          child: const MaterialApp(
            home: ComposeScreen(),
          ),
        ),
      );

      await tester.pumpAndSettle();

      expect(find.byKey(const Key('compose_title')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('compose_fuzz_mode')),
        200.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('compose_fuzz_mode')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('compose_shield_mode')),
        200.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('compose_shield_mode')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('compose_anonymous')),
        200.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('compose_anonymous')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('check_near_duplicates_button')),
        200.0,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.byKey(const Key('check_near_duplicates_button')), findsOneWidget);
    });
  });
}

/// FakeMediaService recording uploadMedia/deleteMedia calls (contract: add a
/// FakeMediaService recording uploadMedia/deleteMedia calls).
class FakeMediaService extends MediaService {
  final List<String> deleteCalls = [];

  @override
  Future<MediaUploadResult> uploadMedia({
    required Uint8List bytes,
    required bool isInAppCamera,
    double? capturedLat,
    double? capturedLng,
    DateTime? capturedAt,
    bool isFuzzed = false,
    String? filename,
  }) async {
    return MediaUploadResult(
      id: 'media_outbox_1',
      url: '/api/v1/media/files/media_outbox_1.jpg',
      thumbnailUrl: '/api/v1/media/files/thumb_media_outbox_1.jpg',
      isVerified: isInAppCamera && capturedLat != null && capturedLng != null,
      watermarkLabel: 'LocalLens Verified',
      derivedHash: 'hash_outbox_1',
      latitude: capturedLat,
      longitude: capturedLng,
      isFuzzed: isFuzzed,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteMedia(String mediaId) async {
    deleteCalls.add(mediaId);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
