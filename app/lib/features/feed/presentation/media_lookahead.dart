import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/utils/media_url.dart';
import '../../../shared/widgets/media_preview_widget.dart';
import '../domain/feed_item.dart';

/// Keep only the latest window. Already started Flutter image loads are shared
/// with visible widgets, so let them finish and keep counting them against the cap.
class MediaLookahead {
  MediaLookahead(this._load);

  final Future<void> Function(ImageProvider) _load;
  final _active = <ImageProvider>{};
  final _pending = <ImageProvider>[];
  final _started = <ImageProvider>{};
  List<ImageProvider> _window = [];
  Timer? _timer;

  void replace(Iterable<ImageProvider> images) {
    final next = images.toSet().toList();
    if (listEquals(next, _window)) return;
    _timer?.cancel();
    _pending.clear();
    _started.retainAll(next);
    _window = next;
    if (next.isEmpty) return;

    // Let fast flings settle before starting speculative downloads.
    _pending.addAll(
      next.where(
        (image) => !_active.contains(image) && !_started.contains(image),
      ),
    );
    _timer = Timer(const Duration(milliseconds: 90), _drain);
  }

  void _drain() {
    if (_timer?.isActive ?? false) return;
    while (_active.length < 2 && _pending.isNotEmpty) {
      final image = _pending.removeAt(0);
      _active.add(image);
      _started.add(image);
      unawaited(_warm(image));
    }
  }

  Future<void> _warm(ImageProvider image) async {
    try {
      await _load(image);
    } catch (_) {
      // A speculative failure must never replace a visible page with an error.
    } finally {
      _active.remove(image);
      _drain();
    }
  }

  void clear() {
    _timer?.cancel();
    _pending.clear();
    _started.clear();
    _window = [];
  }
}

Future<void> warmImage(BuildContext context, ImageProvider image) =>
    precacheImage(image, context, onError: (_, _) {});

bool _photo(String? url) =>
    url != null && url.trim().isNotEmpty && !MediaItem.isVideoUrl(url.trim());

/// Match the first displayed photo in each card, not every gallery attachment.
Iterable<ImageProvider> feedImages(
  BuildContext context,
  Iterable<FeedItem> items,
) sync* {
  for (final item in items.take(3)) {
    final issue = item.issue;
    final talk = item.localTalk;
    final win = item.win;
    final url = [
      issue?.resolutionProof,
      ...?issue?.mediaUrls,
      talk?.imageUrl,
      ...?talk?.mediaUrls,
      win?.beforeImageUrl,
      win?.afterImageUrl,
    ].where(_photo).firstOrNull;
    if (url == null) continue;
    final resolved = resolveMediaUrl(context, url);
    yield win == null ? previewImage(resolved, context: context) : mediaImage(context, resolved);
  }
}

ImageProvider reelImage(String url, {BuildContext? context}) => ResizeImage(
  context == null ? NetworkImage(url) : mediaImage(context, url),
  width: 1920,
  height: 1920,
  policy: ResizeImagePolicy.fit,
);

const reelWindow = 6;

Iterable<ImageProvider> reelImages(
  BuildContext context,
  Iterable<FeedItem> items,
) sync* {
  var distance = 0;
  for (final item in items.take(reelWindow)) {
    distance++;
    final photo = item.issue?.mediaUrls.firstOrNull;
    if (!_photo(photo)) continue;
    if (distance <= 2) {
      yield reelImage(resolveMediaUrl(context, photo), context: context);
    } else if (_photo(item.thumbnailUrl) && item.thumbnailUrl != photo) {
      yield mediaImage(context, resolveMediaUrl(context, item.thumbnailUrl));
    }
  }
}
