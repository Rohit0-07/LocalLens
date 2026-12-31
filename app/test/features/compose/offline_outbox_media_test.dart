import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/config/app_config_provider.dart';
import 'package:local_lens/core/network/api_exceptions.dart';
import 'package:local_lens/core/storage/local_store.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/compose/data/media_service.dart';
import 'package:local_lens/features/compose/domain/captured_media.dart';
import 'package:local_lens/features/compose/domain/compose_draft.dart';
import 'package:local_lens/features/compose/presentation/compose_providers.dart';
import 'package:local_lens/features/feed/domain/issue.dart';
import 'package:local_lens/features/feed/presentation/feed_providers.dart';

import '../../helpers.dart';

const _alice = Session(accessToken: 'alice-token', userId: 1);
const _bob = Session(accessToken: 'bob-token', userId: 2);

class MemoryLocalStore implements LocalStore {
  final Map<String, String> _storage = {};
  Session? _session = _alice;

  String _outboxKey(String kind) => _storage.keys
      .singleWhere((key) => key.startsWith('locallens_outbox_queue_v2_'))
      .replaceFirst('_queue_', '_${kind}_');

  Object? readOutboxState(String kind) =>
      jsonDecode(_storage[_outboxKey(kind)]!);

  Future<void> writeOutboxState(String kind, Object value) =>
      setString(_outboxKey(kind), jsonEncode(value));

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

class UploadCall {
  UploadCall({
    required this.bytes,
    required this.isInAppCamera,
    this.capturedLat,
    this.capturedLng,
    this.capturedAt,
    required this.isFuzzed,
    this.filename,
    required this.url,
  });

  final Uint8List bytes;
  final bool isInAppCamera;
  final double? capturedLat;
  final double? capturedLng;
  final DateTime? capturedAt;
  final bool isFuzzed;
  final String? filename;
  final String url;
}

/// FakeMediaService recording uploadMedia/deleteMedia calls (contract).
class FakeMediaService extends MediaService {
  final List<UploadCall> uploadCalls = [];
  final List<String> deleteCalls = [];
  Future<void> Function()? onUpload;
  Future<void> Function()? onDelete;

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
    final url = '/api/v1/media/files/media_${uploadCalls.length + 1}.jpg';
    uploadCalls.add(UploadCall(
      bytes: bytes,
      isInAppCamera: isInAppCamera,
      capturedLat: capturedLat,
      capturedLng: capturedLng,
      capturedAt: capturedAt,
      isFuzzed: isFuzzed,
      filename: filename,
      url: url,
    ));
    await onUpload?.call();
    final verified = isInAppCamera && capturedLat != null && capturedLng != null;
    return MediaUploadResult(
      id: 'media_${uploadCalls.length}',
      url: url,
      thumbnailUrl: '/api/v1/media/files/thumb_media_${uploadCalls.length}.jpg',
      isVerified: verified,
      watermarkLabel: verified ? 'LocalLens Verified' : 'User Uploaded - Unverified',
      derivedHash: 'hash_${uploadCalls.length}',
      latitude: capturedLat,
      longitude: capturedLng,
      isFuzzed: isFuzzed,
      createdAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteMedia(String mediaId) async {
    deleteCalls.add(mediaId);
    await onDelete?.call();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class CreateIssueCall {
  CreateIssueCall({
    required this.title,
    required this.description,
    required this.category,
    required this.latitude,
    required this.longitude,
    required this.isAnonymous,
    required this.isFuzzed,
    required this.isShielded,
    required this.mediaUrls,
  });

  final String title;
  final String description;
  final String category;
  final double latitude;
  final double longitude;
  final bool isAnonymous;
  final bool isFuzzed;
  final bool isShielded;
  final List<String> mediaUrls;
}

class TrackingFeedRepository extends FakeFeedRepository {
  final List<CreateIssueCall> createIssueCalls = [];
  Future<void> Function()? beforeCreateResult;

  @override
  Future<Issue> createIssue({
    required String title,
    required String description,
    required String category,
    required double latitude,
    required double longitude,
    required bool isAnonymous,
    bool isFuzzed = false,
    bool isShielded = false,
    String? clientDraftId,
    List<String> mediaUrls = const [],
  }) async {
    createIssueCalls.add(CreateIssueCall(
      title: title,
      description: description,
      category: category,
      latitude: latitude,
      longitude: longitude,
      isAnonymous: isAnonymous,
      isFuzzed: isFuzzed,
      isShielded: isShielded,
      mediaUrls: List.of(mediaUrls),
    ));
    await beforeCreateResult?.call();
    return buildIssue(title: title);
  }
}

/// Fails the first [remainingFailures] createIssue calls to simulate an
/// offline flap mid-flush.
class FlakyFeedRepository extends TrackingFeedRepository {
  int remainingFailures = 0;

  @override
  Future<Issue> createIssue({
    required String title,
    required String description,
    required String category,
    required double latitude,
    required double longitude,
    required bool isAnonymous,
    bool isFuzzed = false,
    bool isShielded = false,
    String? clientDraftId,
    List<String> mediaUrls = const [],
  }) async {
    if (remainingFailures > 0) {
      remainingFailures--;
      throw Exception('offline flap');
    }
    return super.createIssue(
      title: title,
      description: description,
      category: category,
      latitude: latitude,
      longitude: longitude,
      isAnonymous: isAnonymous,
      isFuzzed: isFuzzed,
      isShielded: isShielded,
      mediaUrls: mediaUrls,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer buildContainer(
    MemoryLocalStore store,
    TrackingFeedRepository feedRepository,
    FakeMediaService mediaService,
  ) {
    final container = ProviderContainer(overrides: [
      localStoreProvider.overrideWithValue(store),
      feedRepositoryProvider.overrideWithValue(feedRepository),
      mediaServiceProvider.overrideWithValue(mediaService),
    ]);
    addTearDown(container.dispose);
    return container;
  }

  test(
      'flush uploads both captured media with metadata and creates issue with URLs + coords',
      () async {
    final store = MemoryLocalStore();
    final feedRepository = TrackingFeedRepository();
    final mediaService = FakeMediaService();
    final outbox = buildContainer(store, feedRepository, mediaService)
        .read(offlineOutboxProvider);

    final t1 = DateTime.utc(2026, 8, 19, 9, 0);
    final t2 = DateTime.utc(2026, 8, 19, 9, 5);
    final media1 = CapturedMedia(
      bytesBase64: 'aGVsbG8=',
      capturedLat: 19.11,
      capturedLng: 72.87,
      capturedAt: t1,
    );
    final media2 = CapturedMedia(
      bytesBase64: 'd29ybGQ=',
      capturedLat: 19.12,
      capturedLng: 72.88,
      capturedAt: t2,
    );

    final draft = ComposeDraft(
      title: 'Broken streetlight at corner',
      description: 'Dark area at night',
      category: 'lighting',
      isAnonymous: true,
      media: [media1, media2],
    );

    await outbox.enqueue(draft);
    expect(outbox.getPendingQueue(), hasLength(1));

    final flushed = await outbox.flush();
    expect(flushed, 1);
    expect(outbox.getPendingQueue(), isEmpty);

    // Both media uploaded with GPS metadata + in-app flag.
    expect(mediaService.uploadCalls, hasLength(2));
    expect(mediaService.uploadCalls[0].capturedLat, 19.11);
    expect(mediaService.uploadCalls[0].capturedLng, 72.87);
    expect(mediaService.uploadCalls[0].capturedAt, t1);
    expect(mediaService.uploadCalls[0].isInAppCamera, isTrue);
    expect(mediaService.uploadCalls[1].capturedLat, 19.12);
    expect(mediaService.uploadCalls[1].capturedLng, 72.88);
    expect(mediaService.uploadCalls[1].capturedAt, t2);
    expect(mediaService.uploadCalls[1].isInAppCamera, isTrue);

    // createIssue received both uploaded URLs + capture coords.
    expect(feedRepository.createIssueCalls, hasLength(1));
    final issue = feedRepository.createIssueCalls.single;
    expect(issue.mediaUrls, [
      mediaService.uploadCalls[0].url,
      mediaService.uploadCalls[1].url,
    ]);
    expect(issue.latitude, 19.11);
    expect(issue.longitude, 72.87);
  });

  test('flush retry after failed createIssue does not re-upload media',
      () async {
    final store = MemoryLocalStore();
    final feedRepository = FlakyFeedRepository()..remainingFailures = 1;
    final mediaService = FakeMediaService();
    final outbox = buildContainer(store, feedRepository, mediaService)
        .read(offlineOutboxProvider);

    final draft = ComposeDraft(
      id: 'draft_1',
      title: 'Pothole near bus stop',
      media: [
        CapturedMedia(bytesBase64: 'aGVsbG8=', capturedLat: 19.11, capturedLng: 72.87),
        CapturedMedia(bytesBase64: 'd29ybGQ='),
      ],
    );
    await outbox.enqueue(draft);

    // First flush: uploads succeed, createIssue fails (offline flap).
    expect(await outbox.flush(), 0);
    expect(outbox.getPendingQueue(), hasLength(1));
    expect(mediaService.uploadCalls, hasLength(2));
    expect(feedRepository.createIssueCalls, isEmpty);

    // Second flush: createIssue succeeds; no re-upload, same URLs reused.
    feedRepository.remainingFailures = 0;
    expect(await outbox.flush(), 1);
    expect(outbox.getPendingQueue(), isEmpty);
    expect(mediaService.uploadCalls, hasLength(2));
    expect(feedRepository.createIssueCalls, hasLength(1));
    expect(feedRepository.createIssueCalls.single.mediaUrls, [
      mediaService.uploadCalls[0].url,
      mediaService.uploadCalls[1].url,
    ]);
  });

  for (final status in [401, 429]) {
    for (final duringUpload in [true, false]) {
      final step = duringUpload ? 'upload' : 'issue creation';
      test('flush pauses the batch when $step returns $status', () async {
        final store = MemoryLocalStore();
        final repository = TrackingFeedRepository();
        final mediaService = FakeMediaService();
        final outbox = buildContainer(store, repository, mediaService)
            .read(offlineOutboxProvider);
        const report = ComposeDraft(
          id: 'paused',
          title: 'Paused report',
          description: 'Report details',
          media: [
            CapturedMedia(bytesBase64: 'aGVsbG8='),
            CapturedMedia(bytesBase64: 'd29ybGQ='),
          ],
        );
        const later = ComposeDraft(id: 'later', title: 'Later report');
        await outbox.enqueue(report);
        await outbox.enqueue(later);
        await store.writeOutboxState('attempts', {report.id: 4});

        if (duringUpload) {
          mediaService.onUpload = () async {
            if (mediaService.uploadCalls.length == 2) {
              throw MediaUploadException(statusCode: status, message: 'Wait');
            }
          };
        } else {
          repository.beforeCreateResult = () async {
            if (repository.createIssueCalls.last.title == report.title) {
              throw ApiServerException(
                statusCode: status,
                code: 'wait',
                message: 'Wait',
              );
            }
          };
        }

        expect(await outbox.flush(), 0);
        expect(outbox.getPendingQueue(), [report, later]);
        expect(store.readOutboxState('attempts'), {report.id: 4});
        expect(mediaService.deleteCalls, isEmpty);
        expect(mediaService.uploadCalls, hasLength(2));
        expect(repository.createIssueCalls, hasLength(duringUpload ? 0 : 1));

        mediaService.onUpload = null;
        repository.beforeCreateResult = null;
        final restored = buildContainer(store, repository, mediaService)
            .read(offlineOutboxProvider);
        expect(await restored.flush(), 2);
        expect(restored.getPendingQueue(), isEmpty);
        expect(mediaService.uploadCalls, hasLength(duringUpload ? 3 : 2));
        final published = repository.createIssueCalls.reversed.skip(1).first;
        expect(published.title, report.title);
        expect(published.description, report.description);
        expect(published.mediaUrls, [
          mediaService.uploadCalls.first.url,
          mediaService.uploadCalls.last.url,
        ]);
        expect(repository.createIssueCalls.last.title, later.title);
      });
    }
  }

  test('flush drops a report with a permanently invalid photo', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final mediaService = FakeMediaService();
    mediaService.onUpload = () async {
      if (mediaService.uploadCalls.length == 2) {
        throw const MediaUploadException(
          statusCode: 400,
          code: 'invalid_image',
          message: 'Invalid image',
        );
      }
    };
    final outbox = buildContainer(store, repository, mediaService)
        .read(offlineOutboxProvider);
    await outbox.enqueue(const ComposeDraft(
      id: 'invalid',
      title: 'Invalid photo report',
      media: [
        CapturedMedia(bytesBase64: 'aGVsbG8='),
        CapturedMedia(bytesBase64: 'd29ybGQ='),
      ],
    ));

    expect(await outbox.flush(), 0);
    expect(outbox.getPendingQueue(), isEmpty);
    expect(mediaService.deleteCalls, ['media_1']);
    expect(repository.createIssueCalls, isEmpty);
  });

  test(
    'unsaved reports keep separate media and retries across restart',
    () async {
      final store = MemoryLocalStore();
      final repository = TrackingFeedRepository();
      final mediaService = FakeMediaService();
      final outbox = buildContainer(
        store,
        repository,
        mediaService,
      ).read(offlineOutboxProvider);
      await outbox.enqueue(
        const ComposeDraft(
          title: 'First report',
          media: [CapturedMedia(bytesBase64: 'aGVsbG8=')],
        ),
      );
      await outbox.enqueue(
        const ComposeDraft(
          title: 'Second report',
          media: [CapturedMedia(bytesBase64: 'd29ybGQ=')],
        ),
      );
      final ids = outbox.getPendingQueue().map((draft) => draft.id).toList();
      expect(ids.map((id) => id.trim()), everyElement(isNotEmpty));
      expect(ids.toSet(), hasLength(2));

      final restored = buildContainer(
        store,
        repository,
        mediaService,
      ).read(offlineOutboxProvider);
      expect(restored.getPendingQueue().map((draft) => draft.id), ids);
      repository.beforeCreateResult = () async {
        if (repository.createIssueCalls.length == 1) throw Exception('offline');
      };
      expect(await restored.flush(), 1);
      expect(mediaService.uploadCalls.map((call) => utf8.decode(call.bytes)), [
        'hello',
        'world',
      ]);
      expect(repository.createIssueCalls.map((call) => call.mediaUrls), [
        [mediaService.uploadCalls[0].url],
        [mediaService.uploadCalls[1].url],
      ]);
      expect(store.readOutboxState('attempts'), {ids.first: 1});
      expect((store.readOutboxState('uploads') as Map).keys, [ids.first]);

      final retry = buildContainer(
        store,
        repository,
        mediaService,
      ).read(offlineOutboxProvider);
      expect(retry.getPendingQueue().single.id, ids.first);
      expect(await retry.flush(), 1);
      expect(repository.createIssueCalls.last.title, 'First report');
      expect(repository.createIssueCalls.last.mediaUrls, [
        mediaService.uploadCalls.first.url,
      ]);
      expect(mediaService.uploadCalls, hasLength(2));
      expect(retry.getPendingQueue(), isEmpty);
    },
  );

  test(
    'enqueue reserves cached IDs and keeps bound submission upload slots',
    () async {
      final store = MemoryLocalStore();
      final repository = TrackingFeedRepository();
      final mediaService = FakeMediaService();
      final outbox = buildContainer(
        store,
        repository,
        mediaService,
      ).read(offlineOutboxProvider);
      const earlier = ComposeDraft(id: 'queued', title: 'Earlier report');
      await outbox.enqueue(earlier);
      await store.writeOutboxState('attempts', {'attempts-only': 5});
      await store.writeOutboxState('uploads', {
        'uploads-only': [
          {'id': 'orphan-upload', 'url': '/orphan.jpg'},
        ],
      });
      await outbox.enqueue(
        const ComposeDraft(
          id: 'attempts-only',
          title: 'Report with a reserved retry ID',
        ),
      );
      await outbox.enqueue(
        const ComposeDraft(
          id: 'uploads-only',
          title: 'Report with a reserved upload ID',
        ),
      );
      final savedUpload = MediaUploadResult.fromJson({
        'id': 'saved-upload',
        'url': '/saved.jpg',
        'thumbnail_url': '/saved-thumb.jpg',
        'created_at': '2026-08-19T09:00:00Z',
      });
      await outbox.bindSubmission()(
        const ComposeDraft(
          id: 'queued',
          title: 'Partially uploaded report',
          media: [
            CapturedMedia(bytesBase64: 'aGVsbG8='),
            CapturedMedia(bytesBase64: 'd29ybGQ='),
          ],
        ),
        [null, savedUpload],
      );

      final pending = outbox.getPendingQueue();
      expect(pending.first, earlier);
      final assignedIds = pending.skip(1).map((draft) => draft.id).toSet();
      expect(assignedIds, hasLength(3));
      expect(
        assignedIds.intersection({'queued', 'attempts-only', 'uploads-only'}),
        isEmpty,
      );
      final restored = buildContainer(
        store,
        repository,
        mediaService,
      ).read(offlineOutboxProvider);
      expect(restored.getPendingQueue(), pending);
      expect(await restored.flush(), 4);
      expect(mediaService.uploadCalls, hasLength(1));
      expect(utf8.decode(mediaService.uploadCalls.single.bytes), 'hello');
      expect(repository.createIssueCalls.first.mediaUrls, isEmpty);
      expect(repository.createIssueCalls.last.mediaUrls, [
        mediaService.uploadCalls.single.url,
        savedUpload.url,
      ]);
      expect(mediaService.deleteCalls, isEmpty);
    },
  );

  for (final removeFirst in [false, true]) {
    test(
      'repairs persisted IDs ${removeFirst ? 'before removing a draft' : 'before flushing'}',
      () async {
        final store = MemoryLocalStore();
        final repository = TrackingFeedRepository();
        final mediaService = FakeMediaService();
        final outbox = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        await outbox.enqueue(const ComposeDraft(id: 'scope'));
        const drafts = [
          ComposeDraft(
            id: 'shared',
            title: 'First duplicate',
            media: [CapturedMedia(bytesBase64: 'YQ==')],
          ),
          ComposeDraft(
            id: 'shared',
            title: 'Second duplicate',
            media: [CapturedMedia(bytesBase64: 'Yg==')],
          ),
          ComposeDraft(
            title: 'Blank ID',
            media: [CapturedMedia(bytesBase64: 'Yw==')],
          ),
          ComposeDraft(
            id: ' \t',
            title: 'Whitespace ID',
            media: [CapturedMedia(bytesBase64: 'ZA==')],
          ),
          ComposeDraft(
            id: 'unique',
            title: 'Unique ID',
            media: [CapturedMedia(bytesBase64: 'ZQ==')],
          ),
        ];
        const oldIds = ['shared', '', ' \t'];
        const validUpload = {'id': 'valid-upload', 'url': '/valid.jpg'};
        await store.writeOutboxState(
          'queue',
          drafts.map((draft) => draft.toJson()).toList(),
        );
        await store.writeOutboxState('attempts', {
          for (final id in oldIds) id: 5,
          'unique': 2,
        });
        await store.writeOutboxState('uploads', {
          for (final id in oldIds)
            id: [
              {'id': 'ambiguous-upload', 'url': '/ambiguous.jpg'},
            ],
          'unique': [validUpload],
        });
        final expected = removeFirst ? drafts.skip(1).toList() : drafts;
        if (removeFirst) {
          await outbox.removeAt(0);
          expect(
            outbox.getPendingQueue().map((draft) => draft.title),
            expected.map((draft) => draft.title),
          );
          expect(
            outbox.getPendingQueue().map((draft) => draft.id),
            everyElement(isNot(isIn(oldIds))),
          );
          expect(mediaService.deleteCalls, isEmpty);
        }

        final restored = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        List<ComposeDraft>? queueBeforeUpload;
        Object? attemptsBeforeUpload;
        Object? uploadsBeforeUpload;
        mediaService.onUpload = () async {
          queueBeforeUpload ??= restored.getPendingQueue();
          attemptsBeforeUpload ??= store.readOutboxState('attempts');
          uploadsBeforeUpload ??= store.readOutboxState('uploads');
        };
        repository.beforeCreateResult = () async => throw Exception('offline');
        expect(await restored.flush(), 0);
        final repaired = restored.getPendingQueue();
        final ids = repaired.map((draft) => draft.id).toSet();
        expect(ids, hasLength(expected.length));
        expect(ids.intersection(oldIds.toSet()), isEmpty);
        expect(repaired.last.id, 'unique');
        for (var index = 0; index < expected.length; index++) {
          expect(
            repaired[index].copyWith(id: expected[index].id),
            expected[index],
          );
        }
        expect(queueBeforeUpload, repaired);
        expect(attemptsBeforeUpload, {'unique': 2});
        expect(uploadsBeforeUpload, {
          'unique': [validUpload],
        });
        expect(store.readOutboxState('attempts'), {
          for (final id in ids) id: id == 'unique' ? 3 : 1,
        });
        expect(
          mediaService.uploadCalls.map((call) => utf8.decode(call.bytes)),
          removeFirst ? ['b', 'c', 'd'] : ['a', 'b', 'c', 'd'],
        );
        expect(repository.createIssueCalls.map((call) => call.mediaUrls), [
          for (final call in mediaService.uploadCalls) [call.url],
          [validUpload['url']],
        ]);
        expect(mediaService.deleteCalls, isEmpty);
      },
    );
  }

  test('permanently failing draft is dropped and uploaded media deleted',
      () async {
    final store = MemoryLocalStore();
    final feedRepository = FlakyFeedRepository()..remainingFailures = 1000;
    final mediaService = FakeMediaService();
    final outbox = buildContainer(store, feedRepository, mediaService)
        .read(offlineOutboxProvider);

    await outbox.enqueue(ComposeDraft(
      id: 'draft_2',
      title: 'Overflowing drain',
      media: [CapturedMedia(bytesBase64: 'aGVsbG8=')],
    ));

    for (var i = 0; i < 5; i++) {
      await outbox.flush();
    }

    // Draft exceeded its retry budget and was dropped; the uploaded-but-
    // unlinked media row is rolled back like the direct-publish path.
    expect(outbox.getPendingQueue(), isEmpty);
    expect(mediaService.uploadCalls, hasLength(1));
    expect(mediaService.deleteCalls, ['media_1']);
  });

  for (final fails in [false, true]) {
    test(
      'queue edits survive a ${fails ? 'failed' : 'successful'} flush',
      () async {
        final store = MemoryLocalStore();
        final repository = TrackingFeedRepository();
        final mediaService = FakeMediaService();
        final outbox = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        const publishing = ComposeDraft(
          id: 'publishing',
          title: 'Publishing',
          media: [CapturedMedia(bytesBase64: 'YQ==')],
        );
        const removed = ComposeDraft(id: 'removed', title: 'Remove me');
        const added = ComposeDraft(id: 'added', title: 'New report');
        await outbox.enqueue(publishing);
        await outbox.enqueue(removed);
        await store.writeOutboxState('attempts', {removed.id: 2});
        await store.writeOutboxState('uploads', {
          removed.id: [
            {'id': 'old-media', 'url': '/old.jpg'},
          ],
        });

        final started = Completer<void>();
        final release = Completer<void>();
        mediaService.onUpload = () {
          started.complete();
          return release.future;
        };
        if (fails) {
          repository.beforeCreateResult = () async => throw Exception('offline');
        }
        final flushing = outbox.flush();
        await started.future;
        await outbox.enqueue(added);
        await outbox.removeDraft(removed, index: 1);
        expect(outbox.getPendingQueue(), [publishing, added]);
        release.complete();
        expect(await flushing, fails ? 0 : 1);

        expect(outbox.getPendingQueue(), [if (fails) publishing, added]);
        expect(store.readOutboxState('attempts'), {if (fails) publishing.id: 1});
        expect(store.readOutboxState('uploads'), {
          if (fails)
            publishing.id: [
              {'id': 'media_1', 'url': mediaService.uploadCalls.single.url},
            ],
        });
        expect(repository.createIssueCalls.single.title, publishing.title);
        expect(mediaService.deleteCalls, isEmpty);
      },
    );
  }

  for (final sent in [false, true]) {
    test(
      'a removed draft can be re-enqueued while its ${sent ? 'issue' : 'upload'} request runs',
      () async {
        final store = MemoryLocalStore();
        final repository = TrackingFeedRepository();
        final mediaService = FakeMediaService();
        final outbox = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        const draft = ComposeDraft(
          id: 'reuse',
          title: 'Report',
          media: [
            CapturedMedia(bytesBase64: 'YQ=='),
            CapturedMedia(bytesBase64: 'Yg=='),
            CapturedMedia(bytesBase64: 'Yw=='),
          ],
        );
        await outbox.enqueue(draft);
        await store.writeOutboxState('attempts', {draft.id: 2});
        await store.writeOutboxState('uploads', {
          draft.id: [
            {'id': 'old-media', 'url': '/old.jpg'},
          ],
        });

        final started = Completer<void>();
        final release = Completer<void>();
        Future<void> pauseRequest() {
          started.complete();
          return release.future;
        }

        if (sent) {
          repository.beforeCreateResult = pauseRequest;
        } else {
          mediaService.onUpload = pauseRequest;
        }
        final flushing = outbox.flush();
        await started.future;
        await outbox.removeDraft(draft, index: 0);
        await outbox.enqueue(draft);
        final replacement = outbox.getPendingQueue().single;
        expect(replacement.id, isNot(draft.id));
        expect(replacement.copyWith(id: draft.id), draft);

        release.complete();
        expect(await flushing, sent ? 1 : 0);
        expect(outbox.getPendingQueue(), [replacement]);
        expect(store.readOutboxState('attempts'), isEmpty);
        expect(store.readOutboxState('uploads'), isEmpty);
        expect(repository.createIssueCalls, hasLength(sent ? 1 : 0));
        expect(mediaService.uploadCalls, hasLength(sent ? 2 : 1));
        expect(mediaService.deleteCalls, isEmpty);
      },
    );
  }

  test('delete uses the displayed draft when a flush shifts its index', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final mediaService = FakeMediaService();
    final outbox = buildContainer(
      store,
      repository,
      mediaService,
    ).read(offlineOutboxProvider);
    const first = ComposeDraft(id: 'first', title: 'First');
    const second = ComposeDraft(
      id: 'second',
      title: 'Second',
      media: [CapturedMedia(bytesBase64: 'YQ==')],
    );
    const third = ComposeDraft(id: 'third', title: 'Third');
    for (final draft in [first, second, third]) {
      await outbox.enqueue(draft);
    }
    final displayed = outbox.getPendingQueue();
    final started = Completer<void>();
    final release = Completer<void>();
    mediaService.onUpload = () {
      started.complete();
      return release.future;
    };

    final flushing = outbox.flush();
    await started.future;
    expect(outbox.getPendingQueue(), [second, third]);
    await outbox.removeDraft(displayed.first, index: 0);
    expect(outbox.getPendingQueue(), [second, third]);
    await outbox.removeDraft(displayed[1], index: 1);
    expect(outbox.getPendingQueue(), [third]);
    release.complete();

    expect(await flushing, 2);
    expect(repository.createIssueCalls.map((call) => call.title), [
      first.title,
      third.title,
    ]);
    expect(outbox.getPendingQueue(), isEmpty);
  });

  for (final oldId in ['', 'legacy-duplicate']) {
    test(
      'delete targets the rendered legacy row after repairing ${oldId.isEmpty ? 'blank' : 'duplicate'} IDs',
      () async {
        final store = MemoryLocalStore();
        final repository = TrackingFeedRepository();
        final mediaService = FakeMediaService();
        final outbox = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        final background = buildContainer(
          store,
          repository,
          mediaService,
        ).read(offlineOutboxProvider);
        final legacy = ComposeDraft(
          id: oldId,
          title: 'Identical report',
          media: const [CapturedMedia(bytesBase64: 'YQ==')],
        );
        await outbox.enqueue(const ComposeDraft(id: 'seed'));
        await store.writeOutboxState('queue', [legacy.toJson(), legacy.toJson()]);
        final displayed = outbox.getPendingQueue();
        expect(displayed, [legacy, legacy]);

        final started = Completer<void>();
        final release = Completer<void>();
        mediaService.onUpload = () async {
          if (mediaService.uploadCalls.length == 1) return;
          started.complete();
          await release.future;
        };
        final flushing = background.flush();
        await started.future;
        final repaired = outbox.getPendingQueue().single;
        expect(repaired.id, isNot(oldId));
        expect(repaired.copyWith(id: oldId), legacy);

        await outbox.removeDraft(displayed.first, index: 0);
        expect(outbox.getPendingQueue(), [repaired]);
        await outbox.enqueue(legacy);
        final added = outbox.getPendingQueue().last;
        expect(added.id, isNot(oldId));
        expect(added.id, isNot(repaired.id));
        await outbox.removeDraft(displayed[1], index: 1);
        expect(outbox.getPendingQueue(), [added]);
        release.complete();

        expect(await flushing, 1);
        expect(repository.createIssueCalls, hasLength(1));
        expect(outbox.getPendingQueue(), [added]);

        await outbox.enqueue(legacy);
        final reused = outbox.getPendingQueue().last;
        if (oldId.isNotEmpty) expect(reused, legacy);
        await outbox.removeDraft(displayed[1], index: 1);
        expect(outbox.getPendingQueue(), [added, reused]);
      },
    );
  }

  test('a refreshed outbox waits for the prior flush for its account', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final container = buildContainer(store, repository, FakeMediaService());
    final sessions = container.read(sessionProvider.notifier);
    final outbox = container.read(offlineOutboxProvider);
    await outbox.enqueue(const ComposeDraft(id: 'first', title: 'First'));

    final started = Completer<void>();
    final release = Completer<void>();
    repository.beforeCreateResult = () {
      if (repository.createIssueCalls.length != 1) return Future.value();
      started.complete();
      return release.future;
    };
    final flushing = outbox.flush();
    await started.future;
    await sessions.signIn(const Session(accessToken: 'renewed-token', userId: 1));
    final refreshed = container.read(offlineOutboxProvider);
    expect(refreshed, isNot(same(outbox)));
    final refreshedFlush = refreshed.flush();
    await refreshed.enqueue(const ComposeDraft(id: 'second', title: 'Second'));
    await Future<void>.delayed(Duration.zero);
    expect(repository.createIssueCalls.single.title, 'First');
    release.complete();

    expect(await flushing, 1);
    expect(await refreshedFlush, 1);
    expect(repository.createIssueCalls.map((call) => call.title), [
      'First',
      'Second',
    ]);
    expect(refreshed.getPendingQueue(), isEmpty);
  });

  test('scopes queue entries by account and full API base URL', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final container = buildContainer(store, repository, FakeMediaService());
    final origin = container.read(runtimeApiBaseUrlProvider.notifier);
    final sessions = container.read(sessionProvider.notifier);
    const legacy = {
      'locallens_outbox_queue_v1': '[{"title":"Legacy report"}]',
      'locallens_outbox_attempts_v1': '{"legacy":4}',
      'locallens_outbox_uploads_v1': '{"legacy":[]}',
    };
    for (final entry in legacy.entries) {
      await store.setString(entry.key, entry.value);
    }
    origin.state = 'https://api.example.test/reports/v1';
    final firstOutbox = container.read(offlineOutboxProvider);
    expect(firstOutbox.getPendingQueue(), isEmpty);
    await firstOutbox.enqueue(const ComposeDraft(id: 'a', title: 'Alice report'));

    await sessions.signIn(_bob);
    final secondOutbox = container.read(offlineOutboxProvider);
    expect(secondOutbox.getPendingQueue(), isEmpty);
    await secondOutbox.enqueue(const ComposeDraft(id: 'b', title: 'Bob report'));
    await firstOutbox.removeAt(0);
    expect(await secondOutbox.flush(), 1);
    expect(repository.createIssueCalls.single.title, 'Bob report');

    await sessions.signIn(_alice);
    final originalOutbox = container.read(offlineOutboxProvider);
    expect(originalOutbox.pendingCount, 1);
    origin.state = 'https://api.example.test/testing/v1';
    expect(originalOutbox.getPendingQueue(), isEmpty);
    expect(container.read(offlineOutboxProvider).getPendingQueue(), isEmpty);
    origin.state = 'https://api.example.test/reports/v1';
    expect(
      container.read(offlineOutboxProvider).getPendingQueue().single.title,
      'Alice report',
    );
    for (final entry in legacy.entries) {
      expect(store.getString(entry.key), entry.value);
    }

    await sessions.signIn(const Session(accessToken: 'guest-token', userId: 'guest:1'));
    final guestOutbox = container.read(offlineOutboxProvider);
    await guestOutbox.enqueue(const ComposeDraft(id: 'guest', title: 'Guest report'));
    expect(guestOutbox.getPendingQueue(), isEmpty);
    expect(await guestOutbox.flush(), 0);
    await sessions.signOut();
    final signedOut = container.read(offlineOutboxProvider);
    expect(signedOut.getPendingQueue(), isEmpty);
    expect(await signedOut.flush(), 0);
    expect(repository.createIssueCalls, hasLength(1));
  });

  test('an interrupted upload resumes only after its owner signs back in', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final mediaService = FakeMediaService();
    final container = buildContainer(store, repository, mediaService);
    final sessions = container.read(sessionProvider.notifier);
    final outbox = container.read(offlineOutboxProvider);
    await outbox.enqueue(ComposeDraft(
      id: 'a',
      title: 'Alice report',
      media: [
        CapturedMedia(bytesBase64: 'aGVsbG8='),
        CapturedMedia(bytesBase64: 'd29ybGQ='),
      ],
    ));
    await outbox.enqueue(const ComposeDraft(id: 'a2', title: 'Alice second report'));
    final started = Completer<void>();
    final release = Completer<void>();
    mediaService.onUpload = () {
      started.complete();
      return release.future;
    };

    final flushing = outbox.flush();
    await started.future;
    await sessions.signIn(_bob);
    expect(container.read(offlineOutboxProvider).pendingCount, 0);
    release.complete();
    expect(await flushing, 0);
    expect(mediaService.uploadCalls, hasLength(1));
    expect(mediaService.deleteCalls, isEmpty);
    expect(repository.createIssueCalls, isEmpty);

    mediaService.onUpload = null;
    await sessions.signIn(_alice);
    final restored = container.read(offlineOutboxProvider);
    expect(restored.pendingCount, 2);
    expect(await restored.flush(), 2);
    expect(mediaService.uploadCalls, hasLength(2));
    expect(repository.createIssueCalls.first.mediaUrls, [
      mediaService.uploadCalls.first.url,
      mediaService.uploadCalls.last.url,
    ]);
  });

  test('a confirmed publish retires after logout even if the same token is reused', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final container = buildContainer(store, repository, FakeMediaService());
    final sessions = container.read(sessionProvider.notifier);
    final outbox = container.read(offlineOutboxProvider);
    await outbox.enqueue(const ComposeDraft(id: 'a', title: 'First report'));
    await outbox.enqueue(const ComposeDraft(id: 'b', title: 'Second report'));
    final started = Completer<void>();
    final release = Completer<void>();
    repository.beforeCreateResult = () {
      started.complete();
      return release.future;
    };

    final flushing = outbox.flush();
    await started.future;
    await sessions.signOut();
    await sessions.signIn(_alice);
    release.complete();
    expect(await flushing, 1);
    expect(await outbox.flush(), 0);
    expect(repository.createIssueCalls.single.title, 'First report');
    expect(
      container.read(offlineOutboxProvider).getPendingQueue().single.title,
      'Second report',
    );
  });

  test('upload rollback stops when another account signs in', () async {
    final store = MemoryLocalStore();
    final repository = TrackingFeedRepository();
    final mediaService = FakeMediaService();
    final container = buildContainer(store, repository, mediaService);
    final sessions = container.read(sessionProvider.notifier);
    final outbox = container.read(offlineOutboxProvider);
    await outbox.enqueue(ComposeDraft(
      id: 'a',
      title: 'Alice report',
      media: [
        CapturedMedia(bytesBase64: 'aGVsbG8='),
        CapturedMedia(bytesBase64: 'd29ybGQ='),
      ],
    ));
    repository.beforeCreateResult = () async => throw const FormatException();
    final started = Completer<void>();
    final release = Completer<void>();
    mediaService.onDelete = () {
      started.complete();
      return release.future;
    };

    final flushing = outbox.flush();
    await started.future;
    await sessions.signIn(_bob);
    release.complete();
    expect(await flushing, 0);
    expect(mediaService.deleteCalls, ['media_1']);
    expect(container.read(offlineOutboxProvider).pendingCount, 0);
    mediaService.onDelete = null;
    repository.beforeCreateResult = null;
    await sessions.signIn(_alice);
    final restored = container.read(offlineOutboxProvider);
    expect(restored.pendingCount, 1);
    expect(await restored.flush(), 1);
    expect(mediaService.uploadCalls, hasLength(3));
    expect(repository.createIssueCalls.last.mediaUrls, [
      mediaService.uploadCalls.last.url,
      mediaService.uploadCalls[1].url,
    ]);
  });
}
