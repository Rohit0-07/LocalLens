import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config_provider.dart';
import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/storage_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../feed/presentation/feed_providers.dart';
import '../../geo/presentation/providers/geo_providers.dart';
import '../data/hive_draft_store.dart';
import '../data/media_service.dart';
import '../data/offline_outbox_queue.dart';
import '../domain/captured_media.dart';
import '../domain/compose_draft.dart';
import '../domain/draft_store.dart';
import '../domain/near_duplicate_candidate.dart';
import 'media_library_providers.dart';

/// Resolves the coordinates to create an issue at, using the exact same
/// coordinate source as the home feed (`feedCoordinatesProvider`). This
/// guarantees a newly created issue always falls inside the feed's query
/// radius; using real device GPS here while the feed anchors to the fixed
/// reference point could otherwise make new issues invisible.
Future<({double lat, double lng})> _createCoords(Ref ref) async {
  try {
    return await ref.read(feedCoordinatesProvider.future);
  } catch (_) {
    return (lat: defaultLatitude, lng: defaultLongitude);
  }
}

/// Resolves the issue coordinates for a publish: the first attached photo
/// with GPS wins, then the draft's explicit location lock, then the feed
/// reference point.
Future<({double lat, double lng})> resolveComposeCoords(
  Ref ref,
  ComposeDraft draft,
  List<CapturedMedia> media,
) async {
  final gpsMedia = media.where((m) => m.hasGps).firstOrNull;
  if (gpsMedia != null) {
    return (lat: gpsMedia.capturedLat!, lng: gpsMedia.capturedLng!);
  }
  if (draft.latitude != null && draft.longitude != null) {
    return (lat: draft.latitude!, lng: draft.longitude!);
  }
  return _createCoords(ref);
}

final draftStoreProvider = Provider<DraftStore>(
  (ref) => HiveDraftStore(ref.watch(localStoreProvider)),
);

/// The multi-draft list backing the Drafts page. Auto-disposes so a fresh
/// read happens each time the page is opened; explicit invalidation after
/// save/delete keeps an already-open page in sync.
final savedDraftsProvider = FutureProvider.autoDispose<List<ComposeDraft>>(
  (ref) async => ref.watch(draftStoreProvider).loadAll(),
);

final offlineOutboxProvider = Provider<OfflineOutboxQueue>((ref) {
  final session = ref.watch(sessionProvider);
  final config = ref.watch(appConfigProvider);
  final container = ref.container;
  final queue = OfflineOutboxQueue(
    ref.watch(localStoreProvider),
    ref.watch(feedRepositoryProvider),
    ref.watch(mediaServiceProvider),
    session: session,
    apiBaseUrl: config.apiBaseUrl,
    isSessionCurrent: () =>
        identical(container.read(sessionProvider), session) &&
        identical(container.read(appConfigProvider), config),
  );
  ref.onDispose(queue.invalidate);
  return queue;
});

final nearDuplicateCheckProvider =
    FutureProvider.family<
      List<NearDuplicateCandidate>,
      ({double lat, double lng, String? category})
    >((ref, params) async {
      final repo = ref.watch(feedRepositoryProvider);
      return repo.checkNearDuplicates(
        latitude: params.lat,
        longitude: params.lng,
        category: params.category,
        radiusKm: 0.030,
      );
    });

final composeControllerProvider =
    NotifierProvider<ComposeController, ComposeDraft>(ComposeController.new);

class ComposeController extends Notifier<ComposeDraft> {
  Timer? _autosaveTimer;

  @override
  ComposeDraft build() {
    final store = ref.watch(localStoreProvider);
    final raw = store.loadDraft();
    if (raw == null) return const ComposeDraft();
    try {
      return ComposeDraft.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on FormatException {
      return const ComposeDraft();
    }
  }

  Future<void> update(ComposeDraft draft) async {
    state = draft;
    // Debounce the autosave write so fast typing doesn't clobber the draft
    // store on every keystroke. Media is persisted too, so a restart restores
    // attachments instead of dropping them.
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 500), () {
      ref.read(draftStoreProvider).save(state);
    });
  }

  /// Pre-fills the controller with a draft opened from the Drafts page.
  void loadDraft(ComposeDraft draft) {
    _autosaveTimer?.cancel();
    state = draft;
  }

  /// Persists the current composition as a saved draft. When the composition
  /// already belongs to a saved draft (opened from the Drafts page) the same
  /// item is updated in place rather than duplicated.
  Future<ComposeDraft> saveAsDraft({
    List<CapturedMedia> media = const [],
  }) async {
    _autosaveTimer?.cancel();
    final current = state;
    final now = DateTime.now();
    final draft = current.copyWith(
      id: current.id.isNotEmpty ? current.id : _generateDraftId(),
      createdAt: current.createdAt ?? now,
      updatedAt: now,
      media: media,
    );
    await ref.read(draftStoreProvider).saveItem(draft);
    state = draft;
    return draft;
  }

  Future<void> deleteSavedDraft(String id) async {
    await ref.read(draftStoreProvider).deleteItem(id);
  }

  /// Discards the current draft without publishing it.
  Future<void> discard() async {
    _autosaveTimer?.cancel();
    final current = state;
    if (current.id.isNotEmpty) {
      await ref.read(draftStoreProvider).deleteItem(current.id);
    }
    await ref.read(draftStoreProvider).clear();
    state = const ComposeDraft();
  }

  /// Uploads the attached captured media (if any) and publishes the issue
  /// with the resulting media URLs. Falls back to the offline outbox on
  /// failure. Permanent 4xx validation errors (invalid image, bad payload) are
  /// surfaced directly instead of being queued — retries would never succeed.
  Future<bool> submit({List<CapturedMedia> media = const []}) async {
    _autosaveTimer?.cancel();
    final draft = state;
    final current = draft.id.isEmpty
        ? draft.copyWith(id: _generateDraftId())
        : draft;
    state = current;
    final repo = ref.read(feedRepositoryProvider);
    final outbox = ref.read(offlineOutboxProvider);
    final saveToOutbox = outbox.bindSubmission(preserveSubmissionId: true);
    final draftStore = ref.read(draftStoreProvider);
    final mediaService = media.isEmpty ? null : ref.read(mediaServiceProvider);
    final capturedMediaStore = media.isEmpty
        ? null
        : ref.read(capturedMediaStoreProvider);

    final coords = await resolveComposeCoords(ref, current, media);
    final lat = coords.lat;
    final lng = coords.lng;

    final uploaded = List<MediaUploadResult?>.filled(media.length, null);
    bool directSuccess = false;
    var publishing = false;
    try {
      if (mediaService != null) {
        for (var index = 0; index < media.length; index++) {
          outbox.requireActiveSession();
          final m = media[index];
          final result = await mediaService.uploadMedia(
            bytes: base64Decode(m.bytesBase64),
            isInAppCamera: true,
            capturedLat: m.capturedLat,
            capturedLng: m.capturedLng,
            isFuzzed: current.isFuzzed,
            capturedAt: m.capturedAt,
          );
          uploaded[index] = result;
          if (outbox.isActive) {
            await capturedMediaStore!.markUploaded(m.id, result.id);
          }
        }
      }
      outbox.requireActiveSession();
      state = current.copyWith(media: media, latitude: lat, longitude: lng);
      await draftStore.save(state);
      outbox.requireActiveSession();
      publishing = true;
      await repo.createIssue(
        title: current.title,
        description: current.description,
        category: current.category,
        latitude: lat,
        longitude: lng,
        isAnonymous: current.isAnonymous,
        isFuzzed: current.isFuzzed,
        isShielded: current.isShielded,
        mediaUrls: uploaded.nonNulls.map((entry) => entry.url).toList(),
        clientDraftId: current.id,
      );
      directSuccess = true;
    } catch (e) {
      final queuedDraft = current.copyWith(
        media: media,
        latitude: lat,
        longitude: lng,
      );
      if (e is ApiServerException && e.code == 'report_retry_unavailable') {
        await _finishSubmission(draft, draftStore, outbox);
        rethrow;
      }
      if (isSubmissionPauseError(e) || (publishing && !_isValidationError(e))) {
        await saveToOutbox(queuedDraft, uploaded);
        await _finishSubmission(draft, draftStore, outbox);
        return false;
      }
      for (var index = 0; index < uploaded.length; index++) {
        final entry = uploaded[index];
        if (entry == null) continue;
        if (!outbox.isActive) break;
        try {
          await mediaService!.deleteMedia(entry.id);
          uploaded[index] = null;
        } catch (_) {}
      }
      if (outbox.isActive && _isValidationError(e)) {
        await _finishSubmission(draft, draftStore, outbox);
        rethrow;
      }
      await saveToOutbox(
        queuedDraft,
        outbox.isActive ? const [] : uploaded,
      );
    }

    await _finishSubmission(draft, draftStore, outbox);
    return directSuccess;
  }

  Future<void> _finishSubmission(
    ComposeDraft current,
    DraftStore draftStore,
    OfflineOutboxQueue outbox,
  ) async {
    if (!outbox.isActive) return;
    if (current.id.isNotEmpty) {
      await draftStore.deleteItem(current.id);
    }
    if (!outbox.isActive) return;
    await draftStore.clear();
    if (outbox.isActive) state = const ComposeDraft();
  }

  bool _isValidationError(Object e) {
    if (e is MediaUploadException) return e.isValidationError;
    if (e is ApiServerException) {
      return e.statusCode >= 400 &&
          e.statusCode < 500 &&
          !isSubmissionPauseStatus(e.statusCode);
    }
    if (e is FormatException) return true;
    return false;
  }
}

final _draftIdRandom = Random.secure();

String _generateDraftId() {
  final bytes = List.generate(16, (_) => _draftIdRandom.nextInt(256));
  return 'draft_${base64Url.encode(bytes).replaceAll('=', '')}';
}
