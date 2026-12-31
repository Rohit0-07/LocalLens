import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_lens/core/network/api_exceptions.dart';
import 'package:local_lens/core/services/location_service.dart';
import 'package:local_lens/core/storage/local_store.dart';
import 'package:local_lens/features/auth/domain/session.dart';
import 'package:local_lens/features/auth/presentation/auth_providers.dart';
import 'package:local_lens/features/compose/data/media_service.dart';
import 'package:local_lens/features/compose/domain/captured_media.dart';
import 'package:local_lens/features/compose/data/captured_media_store.dart';
import 'package:local_lens/features/compose/domain/compose_draft.dart';
import 'package:local_lens/features/compose/presentation/compose_providers.dart';
import 'package:local_lens/features/compose/presentation/media_library_providers.dart';
import 'package:local_lens/features/feed/domain/issue.dart';

import '../../helpers.dart';

const _owner = Session(accessToken: 'owner-token', userId: 1);
const _other = Session(accessToken: 'other-token', userId: 2);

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

class FakeCapturedMediaStore implements CapturedMediaStore {
  final List<CapturedMedia> items = [];

  @override
  List<CapturedMedia> loadAll() => List.of(items);

  @override
  Future<void> save(CapturedMedia media) async {
    items.add(media);
  }

  @override
  Future<void> saveAll(List<CapturedMedia> items) async {
    for (final m in items) {
      await save(m);
    }
  }

  @override
  Future<void> delete(String id) async {
    items.removeWhere((m) => m.id == id);
  }

  @override
  Future<void> deleteMany(List<String> ids) async {
    items.removeWhere((m) => ids.contains(m.id));
  }

  @override
  Future<void> markUploaded(String id, String remoteMediaId) async {}

  @override
  void clearAll() {
    items.clear();
  }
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
    required this.clientDraftId,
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
  final String? clientDraftId;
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
      clientDraftId: clientDraftId,
    ));
    await beforeCreateResult?.call();
    return buildIssue(title: title);
  }
}

class _FakeLocationService implements LocationService {
  @override
  Future<Position?> getCurrentPosition() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer buildContainer({
    required FakeMediaService mediaService,
    required TrackingFeedRepository feedRepository,
  }) {
    return ProviderContainer(
      overrides: [
        capturedMediaStoreProvider.overrideWithValue(FakeCapturedMediaStore()),
        mediaServiceProvider.overrideWithValue(mediaService),
        localStoreProvider.overrideWithValue(MemoryLocalStore()),
        locationServiceProvider.overrideWithValue(_FakeLocationService()),
        ...mockOverrides(
          authRepository: FakeAuthRepository(),
          feedRepository: feedRepository,
        ),
      ],
    );
  }

  ComposeDraft buildDraft() {
    return ComposeDraft(
      title: 'Broken streetlight at corner',
      description: 'Dark area at night',
      category: 'lighting',
      latitude: 19.11,
      longitude: 72.87,
      isAnonymous: true,
    );
  }

  test(
      'submit passes GPS metadata + in-app flag to uploadMedia and coords + URL to createIssue',
      () async {
    final mediaService = FakeMediaService();
    final feedRepository = TrackingFeedRepository();
    final container = buildContainer(
      mediaService: mediaService,
      feedRepository: feedRepository,
    );
    addTearDown(container.dispose);

    final controller = container.read(composeControllerProvider.notifier);
    controller.update(buildDraft());

    final capturedAt = DateTime.utc(2026, 8, 19, 10, 30);
    final media = CapturedMedia(
      bytesBase64: 'aGVsbG8=',
      capturedLat: 19.11,
      capturedLng: 72.87,
      capturedAt: capturedAt,
    );

    await controller.submit(media: [media]);

    expect(mediaService.uploadCalls, hasLength(1));
    final upload = mediaService.uploadCalls.single;
    expect(upload.isInAppCamera, isTrue);
    expect(upload.capturedLat, 19.11);
    expect(upload.capturedLng, 72.87);
    expect(upload.capturedAt, capturedAt);

    expect(feedRepository.createIssueCalls, hasLength(1));
    final issue = feedRepository.createIssueCalls.single;
    expect(issue.latitude, 19.11);
    expect(issue.longitude, 72.87);
    expect(issue.mediaUrls, [upload.url]);
  });

  test('media without GPS falls back to draft latitude/longitude', () async {
    final mediaService = FakeMediaService();
    final feedRepository = TrackingFeedRepository();
    final container = buildContainer(
      mediaService: mediaService,
      feedRepository: feedRepository,
    );
    addTearDown(container.dispose);

    final controller = container.read(composeControllerProvider.notifier);
    controller.update(buildDraft());

    final media = CapturedMedia(bytesBase64: 'aGVsbG8='); // no GPS

    await controller.submit(media: [media]);

    expect(feedRepository.createIssueCalls, hasLength(1));
    final issue = feedRepository.createIssueCalls.single;
    expect(issue.latitude, 19.11); // draft fallback
    expect(issue.longitude, 72.87); // draft fallback
    expect(issue.mediaUrls, hasLength(1));
  });

  for (final status in [401, 429]) {
    for (final duringUpload in [true, false]) {
      final step = duringUpload ? 'media upload' : 'issue creation';
      test('submit queues the original report and uploads after $step returns $status', () async {
        final mediaService = FakeMediaService();
        final repository = TrackingFeedRepository();
        final container = buildContainer(
          mediaService: mediaService,
          feedRepository: repository,
        );
        addTearDown(container.dispose);
        final controller = container.read(composeControllerProvider.notifier);
        final draft = buildDraft();
        final photos = [
          CapturedMedia(bytesBase64: 'aGVsbG8='),
          CapturedMedia(bytesBase64: 'd29ybGQ='),
        ];
        controller.loadDraft(draft);
        if (duringUpload) {
          mediaService.onUpload = () async {
            if (mediaService.uploadCalls.length == 2) {
              throw MediaUploadException(statusCode: status, message: 'Wait');
            }
          };
        } else {
          repository.beforeCreateResult = () async {
            throw ApiServerException(statusCode: status, code: 'wait', message: 'Wait');
          };
        }

        final outbox = container.read(offlineOutboxProvider);
        expect(await controller.submit(media: photos), isFalse);
        expect(outbox.isActive, isTrue);
        final queued = outbox.getPendingQueue().single;
        expect(queued.id, isNotEmpty);
        expect(queued, draft.copyWith(id: queued.id, media: photos));
        expect(mediaService.deleteCalls, isEmpty);
        expect(mediaService.uploadCalls, hasLength(2));
        expect(repository.createIssueCalls, hasLength(duringUpload ? 0 : 1));

        mediaService.onUpload = null;
        repository.beforeCreateResult = null;
        final sessions = container.read(sessionProvider.notifier);
        await sessions.signIn(_other);
        expect(container.read(offlineOutboxProvider).getPendingQueue(), isEmpty);
        await sessions.signIn(_owner);
        final restored = container.read(offlineOutboxProvider);
        expect(await restored.flush(), 1);
        expect(restored.getPendingQueue(), isEmpty);
        expect(mediaService.uploadCalls, hasLength(duringUpload ? 3 : 2));
        final published = repository.createIssueCalls.last;
        expect(published.title, draft.title);
        expect(published.description, draft.description);
        expect(published.mediaUrls, [
          mediaService.uploadCalls.first.url,
          mediaService.uploadCalls.last.url,
        ]);
      });
    }
  }

  test('lost publish response reuses the persisted key and uploaded photo', () async {
    final media = FakeMediaService();
    final repository = TrackingFeedRepository();
    final container = buildContainer(mediaService: media, feedRepository: repository);
    addTearDown(container.dispose);
    final compose = container.read(composeControllerProvider.notifier);
    final store = container.read(localStoreProvider);
    final outbox = container.read(offlineOutboxProvider);
    compose.loadDraft(buildDraft());
    repository.beforeCreateResult = () async {
      final stored = ComposeDraft.fromJson(
        jsonDecode(store.loadDraft()!) as Map<String, Object?>,
      );
      expect(stored.id, repository.createIssueCalls.single.clientDraftId);
      throw ApiNetworkException('Response lost');
    };

    expect(await compose.submit(media: [CapturedMedia(bytesBase64: 'aGVsbG8=')]), isFalse);
    final first = repository.createIssueCalls.single;
    expect(first.clientDraftId, isNotEmpty);
    expect(outbox.getPendingQueue().single.id, first.clientDraftId);
    expect(media.deleteCalls, isEmpty);
    repository.beforeCreateResult = null;
    expect(await outbox.flush(), 1);
    expect(media.uploadCalls, hasLength(1));
    expect(repository.createIssueCalls.last.clientDraftId, first.clientDraftId);
    expect(repository.createIssueCalls.last.mediaUrls, first.mediaUrls);
  });

  test('submit rolls back an upload when the next photo is invalid', () async {
    const invalid = MediaUploadException(
      statusCode: 400,
      code: 'invalid_image',
      message: 'Invalid image',
    );
    final mediaService = FakeMediaService();
    mediaService.onUpload = () async {
      if (mediaService.uploadCalls.length == 2) throw invalid;
    };
    final repository = TrackingFeedRepository();
    final container = buildContainer(
      mediaService: mediaService,
      feedRepository: repository,
    );
    addTearDown(container.dispose);
    final controller = container.read(composeControllerProvider.notifier);
    controller.loadDraft(buildDraft());

    await expectLater(
      controller.submit(media: [
        CapturedMedia(bytesBase64: 'aGVsbG8='),
        CapturedMedia(bytesBase64: 'aW52YWxpZA=='),
      ]),
      throwsA(same(invalid)),
    );
    expect(mediaService.deleteCalls, ['media_1']);
    expect(repository.createIssueCalls, isEmpty);
    expect(container.read(offlineOutboxProvider).getPendingQueue(), isEmpty);
  });

  test('submit keeps the session that started coordinate resolution', () async {
    final mediaService = FakeMediaService();
    final feedRepository = TrackingFeedRepository();
    final container = buildContainer(
      mediaService: mediaService,
      feedRepository: feedRepository,
    );
    addTearDown(container.dispose);
    final sessions = container.read(sessionProvider.notifier);
    final controller = container.read(composeControllerProvider.notifier);
    await controller.update(buildDraft());

    final submitting = controller.submit();
    await sessions.signIn(_other);
    expect(await submitting, isFalse);
    expect(feedRepository.createIssueCalls, isEmpty);
    expect(container.read(offlineOutboxProvider).pendingCount, 0);

    await sessions.signIn(_owner);
    expect(container.read(offlineOutboxProvider).getPendingQueue().single.title,
        buildDraft().title);
  });

  test('submit preserves a finished upload for its original account', () async {
    final mediaService = FakeMediaService();
    final feedRepository = TrackingFeedRepository();
    final container = buildContainer(
      mediaService: mediaService,
      feedRepository: feedRepository,
    );
    addTearDown(container.dispose);
    final sessions = container.read(sessionProvider.notifier);
    final controller = container.read(composeControllerProvider.notifier);
    await controller.update(buildDraft());
    final started = Completer<void>();
    final release = Completer<void>();
    mediaService.onUpload = () {
      started.complete();
      return release.future;
    };

    final submitting = controller.submit(media: [
      CapturedMedia(bytesBase64: 'aGVsbG8='),
      CapturedMedia(bytesBase64: 'd29ybGQ='),
    ]);
    await started.future;
    await sessions.signIn(_other);
    release.complete();
    expect(await submitting, isFalse);
    expect(mediaService.uploadCalls, hasLength(1));
    expect(mediaService.deleteCalls, isEmpty);
    expect(feedRepository.createIssueCalls, isEmpty);
    expect(container.read(offlineOutboxProvider).pendingCount, 0);

    mediaService.onUpload = null;
    await sessions.signIn(_owner);
    final restored = container.read(offlineOutboxProvider);
    expect(restored.pendingCount, 1);
    expect(await restored.flush(), 1);
    expect(mediaService.uploadCalls, hasLength(2));
    expect(feedRepository.createIssueCalls.single.mediaUrls,
        mediaService.uploadCalls.map((entry) => entry.url).toList());
  });
}
