import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../../../core/network/api_exceptions.dart';
import '../../../core/storage/local_store.dart';
import '../../auth/domain/session.dart';
import '../../feed/domain/feed_repository.dart';
import '../../feed/presentation/feed_providers.dart';
import '../domain/captured_media.dart';
import '../domain/compose_draft.dart';
import 'media_service.dart';

/// Media uploaded during a previous flush attempt of the same draft, persisted
/// so retries skip re-upload instead of creating duplicate server rows.
class _UploadedMedia {
  const _UploadedMedia(this.id, this.url);

  final String id;
  final String url;

  Map<String, String> toJson() => {'id': id, 'url': url};

  static _UploadedMedia? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'];
    final url = json['url'];
    if (id is String && id.isNotEmpty && url is String && url.isNotEmpty) {
      return _UploadedMedia(id, url);
    }
    return null;
  }
}

class _SerialQueue {
  Future<void> _tail = Future.value();

  Future<T> run<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then((_) {}, onError: (Object _) {});
    return next;
  }
}

typedef _LegacySlot = ({int generation, int index, String id});

class _OutboxScope {
  final storage = _SerialQueue();
  final flushes = _SerialQueue();
  final reservedIds = <String>{};
  // Equal legacy draft values can represent different rendered rows.
  final legacySelections = Expando<_LegacySlot>();
  final repairedIds = <_LegacySlot, String>{};
  int repairGeneration = 0;
}

class OfflineOutboxQueue {
  OfflineOutboxQueue(
    this._localStore,
    this._feedRepository,
    this._mediaService, {
    required Session? session,
    required String apiBaseUrl,
    required this._isSessionCurrent,
  }) : _session = session,
       _scope = _storageScope(session, apiBaseUrl);

  static String? _storageScope(Session? session, String apiBaseUrl) {
    if (session == null || session.isGuest || session.accessToken.isEmpty) {
      return null;
    }
    final userId = session.userId.toString();
    if (userId.isEmpty || userId.startsWith('guest')) return null;

    // Hive limits string key length. Hash the account and full base URL so
    // scopes stay distinct without storing credentials in key names.
    return sha256
        .convert(utf8.encode(jsonEncode([apiBaseUrl, userId])))
        .toString();
  }

  final LocalStore _localStore;
  final FeedRepository _feedRepository;
  final MediaService _mediaService;
  final Session? _session;
  final bool Function() _isSessionCurrent;
  final String? _scope;
  bool _invalidated = false;

  static final _scopes = Expando<Map<String, _OutboxScope>>();
  late final _OutboxScope? _scopeState = _scope == null
      ? null
      : (_scopes[_localStore] ??= {}).putIfAbsent(_scope, _OutboxScope.new);

  String get _outboxKey => 'locallens_outbox_queue_v2_$_scope';
  String get _attemptsKey => 'locallens_outbox_attempts_v2_$_scope';
  String get _uploadsKey => 'locallens_outbox_uploads_v2_$_scope';
  static const int _maxAttempts = 5;
  static final _draftIdRandom = Random.secure();

  // Reading the current config can dispose this queue synchronously if an
  // API base URL change was waiting for Riverpod to recompute it.
  bool get _isCurrentScope =>
      !_invalidated && _scope != null && _isSessionCurrent() && !_invalidated;

  bool get isActive {
    final session = _session;
    return _isCurrentScope &&
        session != null &&
        _localStore.restoreAccessToken() == session.accessToken &&
        _localStore.restoreUserId() == session.userId.toString();
  }

  void invalidate() => _invalidated = true;

  void requireActiveSession() {
    if (!isActive) {
      throw ApiUnauthorizedException(
        statusCode: 401,
        code: 'unauthorized',
        message: 'Session expired',
      );
    }
  }

  /// Captures permission to save one in-progress submission to its original
  /// owner if the session changes while preparing or sending it.
  Future<void> Function(ComposeDraft, List<MediaUploadResult?>)
  bindSubmission({bool preserveSubmissionId = false}) {
    requireActiveSession();
    return (draft, uploaded) => _scopeState!.storage.run(
      () => _enqueue(draft, uploaded, preserveSubmissionId: preserveSubmissionId),
    );
  }

  int get pendingCount => getPendingQueue().length;

  /// Serializes flushes even when a session refresh recreates the queue.
  Future<int> flush() async {
    final scope = _scopeState;
    if (scope == null) return 0;
    return scope.flushes.run(() => _flushInternal(scope));
  }

  Future<int> _flushInternal(_OutboxScope scope) async {
    final snapshot = await scope.storage.run(() async {
      if (!isActive) return null;
      final queue = _loadQueue();
      if (queue.isEmpty) return null;

      final attempts = _loadAttempts();
      final uploads = _loadUploads();
      final repairs = _repairDraftIds(queue, attempts, uploads);
      if (repairs.isNotEmpty) {
        await _saveRepairedCaches(attempts, uploads);
        await _saveQueue(queue, repairs: repairs);
      }
      // A deleted ID still belongs to this snapshot until its flush finishes.
      scope.reservedIds.addAll(queue.map((draft) => draft.id));
      return (queue, attempts, uploads);
    });
    if (snapshot == null) return 0;

    final (queue, attempts, uploads) = snapshot;
    var successCount = 0;
    try {
      for (final draft in queue) {
        if (!isActive) break;
        if (!_isPending(draft.id)) continue;
        final (published, paused) = await _flushDraft(
          draft,
          attempts[draft.id] ?? 0,
          uploads[draft.id],
        );
        if (paused) break;
        if (published) successCount++;
      }
    } finally {
      scope.reservedIds.clear();
    }
    return successCount;
  }

  Future<(bool published, bool paused)> _flushDraft(
    ComposeDraft draft,
    int previousAttempts,
    List<_UploadedMedia?>? cachedUploads,
  ) async {
    final uploaded = cachedUploads ?? <_UploadedMedia?>[];
    var published = false;
    var paused = false;
    var attempt = previousAttempts;
    var shouldDrop = attempt >= _maxAttempts;
    if (!shouldDrop) {
      try {
        published = await _publishDraft(draft, uploaded);
      } catch (error) {
        if (error is ApiServerException &&
            error.code == 'report_retry_unavailable') {
          // Retire the queued entry while preserving the report's attachments.
          await _mergeDraftResult(
            draft.id,
            retire: true,
            attempt: null,
            uploaded: null,
          );
          return (false, false);
        }
        paused = isSubmissionPauseError(error);
        if (!paused && isActive) {
          // Validation errors are permanent. Other errors use the retry budget.
          if (_isValidationError(error)) {
            shouldDrop = true;
          } else {
            shouldDrop = ++attempt >= _maxAttempts;
          }
        }
      }
    }

    final retire =
        published ||
        (shouldDrop && await _deleteUnlinkedMedia(draft.id, uploaded));
    // The keys still belong to this queue's owner after invalidation. Preserve
    // interrupted work and retain the result of any already confirmed publish.
    await _mergeDraftResult(
      draft.id,
      retire: retire,
      attempt: attempt == previousAttempts ? null : attempt,
      uploaded: cachedUploads != null || uploaded.isNotEmpty ? uploaded : null,
    );
    return (published, paused);
  }

  Future<bool> _publishDraft(
    ComposeDraft draft,
    List<_UploadedMedia?> uploaded,
  ) async {
    final coords = _resolveCoords(draft);
    final mediaUrls = <String>[];
    for (var index = 0; index < draft.media.length; index++) {
      final existing = index < uploaded.length ? uploaded[index] : null;
      if (existing != null) {
        mediaUrls.add(existing.url);
        continue;
      }
      if (!isActive || !_isPending(draft.id)) return false;
      final result = await _uploadMedia(draft.media[index], draft.isFuzzed);
      while (uploaded.length <= index) {
        uploaded.add(null);
      }
      uploaded[index] = _UploadedMedia(result.id, result.url);
      mediaUrls.add(result.url);
    }
    if (!isActive || !_isPending(draft.id)) return false;
    await _feedRepository.createIssue(
      title: draft.title,
      description: draft.description,
      category: draft.category,
      latitude: coords.lat,
      longitude: coords.lng,
      isAnonymous: draft.isAnonymous,
      isFuzzed: draft.isFuzzed,
      isShielded: draft.isShielded,
      mediaUrls: mediaUrls,
      clientDraftId: draft.id,
    );
    return true;
  }

  Future<void> _mergeDraftResult(
    String id, {
    required bool retire,
    required int? attempt,
    required List<_UploadedMedia?>? uploaded,
  }) => _scopeState!.storage.run(() async {
    final queue = _loadQueue();
    if (!queue.any((draft) => draft.id == id)) return;
    if (retire) {
      await _retireDrafts(queue, _loadAttempts(), _loadUploads(), {id});
      return;
    }
    if (attempt != null) {
      await _saveAttempts(_loadAttempts()..[id] = attempt);
    }
    if (uploaded != null) {
      await _saveUploads(_loadUploads()..[id] = uploaded);
    }
  });

  bool _isPending(String id) => _loadQueue().any((draft) => draft.id == id);

  Future<void> _retireDrafts(
    List<ComposeDraft> queue,
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
    Set<String> ids, {
    Map<_LegacySlot, String> repairs = const {},
  }) async {
    await _saveQueue(
      queue..removeWhere((draft) => ids.contains(draft.id)),
      repairs: repairs,
    );
    _scopeState!.repairedIds.removeWhere((_, id) => ids.contains(id));
    final previousAttempts = attempts.length;
    final previousUploads = uploads.length;
    attempts.removeWhere((id, _) => ids.contains(id));
    uploads.removeWhere((id, _) => ids.contains(id));
    if (attempts.length != previousAttempts) await _saveAttempts(attempts);
    if (uploads.length != previousUploads) await _saveUploads(uploads);
  }

  Map<String, int> _loadAttempts() {
    final raw = _localStore.getString(_attemptsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(k as String, (v as num?)?.toInt() ?? 0),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveAttempts(Map<String, int> attempts) async {
    await _localStore.setString(_attemptsKey, jsonEncode(attempts));
  }

  Map<String, List<_UploadedMedia?>> _loadUploads() {
    final raw = _localStore.getString(_uploadsKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map(
        (k, v) => MapEntry(
          k as String,
          (v as List<Object?>?)?.map(_UploadedMedia.fromJson).toList() ??
              <_UploadedMedia?>[],
        ),
      );
    } catch (_) {
      return {};
    }
  }

  Future<void> _saveUploads(Map<String, List<_UploadedMedia?>> uploads) async {
    await _localStore.setString(
      _uploadsKey,
      jsonEncode(
        uploads.map((k, v) => MapEntry(k, v.map((e) => e?.toJson()).toList())),
      ),
    );
  }

  /// Deletes server media rows that were uploaded but never linked to an
  /// issue, mirroring the direct-publish path's rollback.
  Future<bool> _deleteUnlinkedMedia(
    String draftId,
    List<_UploadedMedia?> uploaded,
  ) async {
    for (var index = 0; index < uploaded.length; index++) {
      final id = uploaded[index]?.id;
      if (id == null || id.isEmpty) continue;
      if (!isActive || !_isPending(draftId)) return false;
      try {
        await _mediaService.deleteMedia(id);
        uploaded[index] = null;
      } catch (_) {}
    }
    return true;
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

  List<ComposeDraft> getPendingQueue() {
    if (!_isCurrentScope) return [];
    final queue = _loadQueue();
    final scope = _scopeState!;
    final ambiguousIds = _ambiguousDraftIds(queue);
    for (var index = 0; index < queue.length; index++) {
      final draft = queue[index];
      if (ambiguousIds.contains(draft.id)) {
        scope.legacySelections[draft] = (
          generation: scope.repairGeneration,
          index: index,
          id: draft.id,
        );
      }
    }
    return queue;
  }

  List<ComposeDraft> _loadQueue() {
    final raw = _localStore.getString(_outboxKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final List<dynamic> list = jsonDecode(raw) as List<dynamic>;
      return list
          .map((item) => ComposeDraft.fromJson(item as Map<String, Object?>))
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> enqueue(ComposeDraft draft) async {
    if (!isActive) return;
    await _scopeState!.storage.run(() async {
      if (isActive) await _enqueue(draft, const []);
    });
  }

  Future<void> _enqueue(
    ComposeDraft draft,
    List<MediaUploadResult?> uploaded, {
    bool preserveSubmissionId = false,
  }) async {
    final queue = _loadQueue();
    // A submission can already be waiting in the outbox after a restart.
    if (preserveSubmissionId && queue.any((item) => item.id == draft.id)) return;
    final uploads = _loadUploads();
    final occupied = _occupiedIds(queue, _loadAttempts(), uploads);
    final needsId = draft.id.trim().isEmpty ||
        (!preserveSubmissionId && occupied.contains(draft.id));
    final queuedDraft = needsId ? draft.copyWith(id: _allocateDraftId(occupied)) : draft;
    if (uploaded.any((entry) => entry != null)) {
      uploads[queuedDraft.id] = [
        for (final entry in uploaded)
          if (entry == null) null else _UploadedMedia(entry.id, entry.url),
      ];
      await _saveUploads(uploads);
    }
    await _saveQueue(queue..add(queuedDraft));
  }

  Future<void> removeAt(int index) async {
    final queue = getPendingQueue();
    if (index < 0 || index >= queue.length) return;
    await removeDraft(queue[index], index: index);
  }

  /// Removes the draft as displayed, even if earlier rows have since synced.
  Future<void> removeDraft(ComposeDraft draft, {required int index}) =>
      _removeDrafts(draft: draft, index: index);

  Future<void> removeAll() => _removeDrafts();

  Future<void> _removeDrafts({ComposeDraft? draft, int? index}) async {
    if (!isActive) return;
    await _scopeState!.storage.run(() async {
      if (!isActive) return;
      final queue = _loadQueue();
      final selectedIndex = draft == null
          ? null
          : _selectedDraftIndex(queue, draft, index);
      if (selectedIndex == -1) return;
      final attempts = _loadAttempts();
      final uploads = _loadUploads();
      final repairs = _repairDraftIds(queue, attempts, uploads);
      if (repairs.isNotEmpty) {
        await _saveRepairedCaches(attempts, uploads);
      }
      final ids = selectedIndex == null
          ? queue.map((draft) => draft.id).toSet()
          : {queue[selectedIndex].id};
      await _retireDrafts(queue, attempts, uploads, ids, repairs: repairs);
    });
  }

  int _selectedDraftIndex(
    List<ComposeDraft> queue,
    ComposeDraft draft,
    int? index,
  ) {
    final scope = _scopeState!;
    final original = scope.legacySelections[draft];
    if (original != null && original.generation != scope.repairGeneration) {
      // A stale legacy card can only delete its own repaired row.
      if (original.index != index) return -1;
      final repairedId = scope.repairedIds[original];
      return queue.indexWhere(
        (current) =>
            current.id == repairedId && current.copyWith(id: draft.id) == draft,
      );
    }

    final first = queue.indexOf(draft);
    if (first == queue.lastIndexOf(draft)) return first;
    if (index == null || index < 0 || index >= queue.length) return -1;
    return queue[index] == draft ? index : -1;
  }

  Set<String> _occupiedIds(
    List<ComposeDraft> queue,
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
  ) => {
    for (final draft in queue) draft.id,
    ...attempts.keys,
    ...uploads.keys,
    ..._scopeState!.reservedIds,
    for (final original in _scopeState.repairedIds.keys) original.id,
  };

  String _allocateDraftId(Set<String> occupied) {
    String id;
    do {
      final bytes = List.generate(16, (_) => _draftIdRandom.nextInt(256));
      id = 'draft_${base64Url.encode(bytes).replaceAll('=', '')}';
    } while (!occupied.add(id));
    return id;
  }

  Set<String> _ambiguousDraftIds(List<ComposeDraft> queue) {
    final seen = <String>{};
    return {
      for (final draft in queue)
        if (draft.id.trim().isEmpty || !seen.add(draft.id)) draft.id,
    };
  }

  Map<_LegacySlot, String> _repairDraftIds(
    List<ComposeDraft> queue,
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
  ) {
    final ambiguousIds = _ambiguousDraftIds(queue);
    if (ambiguousIds.isEmpty) return {};

    final occupied = _occupiedIds(queue, attempts, uploads);
    final generation = _scopeState!.repairGeneration;
    final repairs = <_LegacySlot, String>{};
    for (var i = 0; i < queue.length; i++) {
      final draft = queue[i];
      if (ambiguousIds.contains(draft.id)) {
        final repairedId = _allocateDraftId(occupied);
        queue[i] = draft.copyWith(id: repairedId);
        repairs[(generation: generation, index: i, id: draft.id)] = repairedId;
      }
    }
    for (final id in ambiguousIds) {
      attempts.remove(id);
      uploads.remove(id);
    }
    return repairs;
  }

  Future<void> _saveRepairedCaches(
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
  ) async {
    // Retire ambiguous cache entries before saving a queue with those IDs fixed.
    // An interrupted repair can then safely start again from the old queue.
    await _saveAttempts(attempts);
    await _saveUploads(uploads);
  }

  Future<void> _saveQueue(
    List<ComposeDraft> queue, {
    Map<_LegacySlot, String> repairs = const {},
  }) async {
    final raw = jsonEncode(queue.map((d) => d.toJson()).toList());
    await _localStore.setString(_outboxKey, raw);
    if (repairs.isNotEmpty) {
      final scope = _scopeState!;
      scope.repairedIds.addAll(repairs);
      scope.repairGeneration++;
    }
  }

  /// Resolves the issue coordinates for an outbox draft: explicit draft lock
  /// first, then the first attached photo's GPS, then the feed reference point.
  ({double lat, double lng}) _resolveCoords(ComposeDraft draft) {
    final gpsMedia = draft.media.where((m) => m.hasGps).firstOrNull;
    final lat = draft.latitude ?? gpsMedia?.capturedLat ?? defaultLatitude;
    final lng = draft.longitude ?? gpsMedia?.capturedLng ?? defaultLongitude;
    return (lat: lat, lng: lng);
  }

  Future<MediaUploadResult> _uploadMedia(
    CapturedMedia media,
    bool isFuzzed,
  ) async {
    Uint8List bytes;
    try {
      bytes = base64Decode(media.bytesBase64);
    } catch (_) {
      bytes = Uint8List(0);
    }
    return _mediaService.uploadMedia(
      bytes: bytes,
      isInAppCamera: true,
      capturedLat: media.capturedLat,
      capturedLng: media.capturedLng,
      isFuzzed: isFuzzed,
      capturedAt: media.capturedAt,
    );
  }
}
