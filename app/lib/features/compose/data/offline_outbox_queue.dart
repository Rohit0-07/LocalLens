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
  bindSubmission() {
    requireActiveSession();
    return _enqueue;
  }

  int get pendingCount => getPendingQueue().length;

  Future<void> _inFlight = Future.value();

  /// Rejects concurrent flushes by deferring to the one already running, so a
  /// radio flap + app-start sync can't publish the same draft twice.
  Future<int> flush() {
    final running = _inFlight;
    final next = running.then((_) => _flushInternal());
    _inFlight = next.then((_) {}, onError: (Object _) {});
    return next;
  }

  Future<int> _flushInternal() async {
    if (!isActive) return 0;
    final queue = _loadQueue();
    if (queue.isEmpty) return 0;

    final attempts = _loadAttempts();
    final uploads = _loadUploads();
    if (_repairDraftIds(queue, attempts, uploads)) {
      await _saveRepairedCaches(attempts, uploads);
      await _saveQueue(queue);
    }

    int successCount = 0;
    final remaining = <ComposeDraft>[];

    var index = 0;
    drafts:
    for (; index < queue.length; index++) {
      if (!isActive) break;
      final draft = queue[index];
      if ((attempts[draft.id] ?? 0) >= _maxAttempts) {
        // Permanently failing draft; drop it rather than retry forever.
        if (!await _deleteUnlinkedMedia(uploads[draft.id] ?? [])) break;
        attempts.remove(draft.id);
        uploads.remove(draft.id);
        continue;
      }
      try {
        final coords = _resolveCoords(draft);
        final uploaded = uploads.putIfAbsent(
          draft.id,
          () => List<_UploadedMedia?>.filled(
            draft.media.length,
            null,
            growable: true,
          ),
        );
        final mediaUrls = <String>[];
        for (var i = 0; i < draft.media.length; i++) {
          final existing = i < uploaded.length ? uploaded[i] : null;
          if (existing != null) {
            mediaUrls.add(existing.url);
            continue;
          }
          if (!isActive) break drafts;
          final result = await _uploadMedia(draft.media[i], draft.isFuzzed);
          while (uploaded.length <= i) {
            uploaded.add(null);
          }
          uploaded[i] = _UploadedMedia(result.id, result.url);
          mediaUrls.add(result.url);
        }
        if (!isActive) break;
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
        );
        uploads.remove(draft.id);
        attempts.remove(draft.id);
        successCount++;
      } catch (e) {
        if (!isActive) break;
        // Permanent validation failures (invalid_image, media_too_large, 400
        // base64) will never succeed on retry — drop immediately instead of
        // burning the 5-attempt budget and misleading the user with lingering
        // outbox entries.
        final permanent = _isValidationError(e);
        final attempt = (attempts[draft.id] ?? 0) + 1;
        if (!permanent) attempts[draft.id] = attempt;
        if (!permanent && attempt < _maxAttempts) {
          remaining.add(draft);
        } else {
          // Draft exceeded its retry budget; roll back media that were
          // uploaded but never linked to an issue, mirroring the direct path.
          if (!await _deleteUnlinkedMedia(uploads[draft.id] ?? [])) break;
          uploads.remove(draft.id);
          if (permanent) attempts.remove(draft.id);
        }
      }
    }

    // The keys still belong to this queue's owner after invalidation. Preserve
    // interrupted work and retain the result of any already confirmed publish.
    remaining.addAll(queue.skip(index));
    await _saveQueue(remaining);
    await _saveAttempts(attempts);
    await _saveUploads(uploads);
    return successCount;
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
  Future<bool> _deleteUnlinkedMedia(List<_UploadedMedia?> uploaded) async {
    for (var index = 0; index < uploaded.length; index++) {
      final id = uploaded[index]?.id;
      if (id == null || id.isEmpty) continue;
      if (!isActive) return false;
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
      return e.statusCode >= 400 && e.statusCode < 500;
    }
    if (e is FormatException) return true;
    return false;
  }

  List<ComposeDraft> getPendingQueue() => _isCurrentScope ? _loadQueue() : [];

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
    if (isActive) await _enqueue(draft, const []);
  }

  Future<void> _enqueue(
    ComposeDraft draft,
    List<MediaUploadResult?> uploaded,
  ) async {
    var queue = _loadQueue();
    final uploads = _loadUploads();
    final occupied = _occupiedIds(queue, _loadAttempts(), uploads);
    final queuedDraft = draft.id.trim().isEmpty || occupied.contains(draft.id)
        ? draft.copyWith(id: _allocateDraftId(occupied))
        : draft;
    if (uploaded.any((entry) => entry != null)) {
      uploads[queuedDraft.id] = [
        for (final entry in uploaded)
          if (entry == null) null else _UploadedMedia(entry.id, entry.url),
      ];
      await _saveUploads(uploads);
      queue = _loadQueue();
    }
    await _saveQueue(queue..add(queuedDraft));
  }

  Future<void> removeAt(int index) => _removeDrafts(index: index);

  Future<void> removeAll() => _removeDrafts();

  Future<void> _removeDrafts({int? index}) async {
    if (!isActive) return;
    final queue = _loadQueue();
    if (index != null && (index < 0 || index >= queue.length)) return;
    final attempts = _loadAttempts();
    final uploads = _loadUploads();
    if (_repairDraftIds(queue, attempts, uploads)) {
      await _saveRepairedCaches(attempts, uploads);
    }
    if (index == null) {
      queue.clear();
    } else {
      queue.removeAt(index);
    }
    await _saveQueue(queue);
  }

  Set<String> _occupiedIds(
    List<ComposeDraft> queue,
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
  ) => {for (final draft in queue) draft.id, ...attempts.keys, ...uploads.keys};

  String _allocateDraftId(Set<String> occupied) {
    String id;
    do {
      final bytes = List.generate(16, (_) => _draftIdRandom.nextInt(256));
      id = 'draft_${base64Url.encode(bytes).replaceAll('=', '')}';
    } while (!occupied.add(id));
    return id;
  }

  bool _repairDraftIds(
    List<ComposeDraft> queue,
    Map<String, int> attempts,
    Map<String, List<_UploadedMedia?>> uploads,
  ) {
    final seen = <String>{};
    final ambiguousIds = {
      for (final draft in queue)
        if (draft.id.trim().isEmpty || !seen.add(draft.id)) draft.id,
    };
    if (ambiguousIds.isEmpty) return false;

    final occupied = _occupiedIds(queue, attempts, uploads);
    for (var i = 0; i < queue.length; i++) {
      final draft = queue[i];
      if (ambiguousIds.contains(draft.id)) {
        queue[i] = draft.copyWith(id: _allocateDraftId(occupied));
      }
    }
    for (final id in ambiguousIds) {
      attempts.remove(id);
      uploads.remove(id);
    }
    return true;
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

  Future<void> _saveQueue(List<ComposeDraft> queue) async {
    final raw = jsonEncode(queue.map((d) => d.toJson()).toList());
    await _localStore.setString(_outboxKey, raw);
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
