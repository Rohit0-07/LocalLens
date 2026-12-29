import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_lens/core/utils/media_url.dart';
import 'package:local_lens/features/feed/domain/feed_item.dart';
import 'package:local_lens/features/feed/presentation/media_lookahead.dart';
import 'package:local_lens/shared/widgets/media_preview_widget.dart';

FeedItem _photo(int id, {bool cover = true, String? url}) => FeedItem.fromJson({
  'id': id,
  'title': 'Issue',
  'description': 'Description',
  'category': 'road',
  'status': 'open',
  'latitude': 19.1,
  'longitude': 72.8,
  'is_anonymous': true,
  'reporter_label': 'tester',
  'created_at': '2026-12-29T00:00:00Z',
  'media_urls': [url ?? '/$id.jpg', '/another.jpg'],
  if (cover) 'thumbnail_url': '/thumb_$id.jpg',
});

Future<BuildContext> _mount(WidgetTester tester) async {
  await tester.pumpWidget(
    const MediaUrlScope(
      apiBaseUrl: 'https://local.test/api/v1',
      child: SizedBox(),
    ),
  );
  return tester.element(find.byType(SizedBox));
}

void main() {
  testWidgets(
    'Home warms only the first preview of three cards using display keys',
    (tester) async {
      final context = await _mount(tester);
      final items = List.generate(10, (i) => _photo(i));
      expect(feedImages(context, items), [
        for (var i = 0; i < 3; i++) previewImage('https://local.test/$i.jpg'),
      ]);
      expect(reelImages(context, items), [
        reelImage('https://local.test/0.jpg'),
        reelImage('https://local.test/1.jpg'),
        for (var i = 2; i < 6; i++)
          NetworkImage('https://local.test/thumb_$i.jpg'),
      ]);
      expect(
        reelImages(context, [
          _photo(1, url: '/clip.mp4?token=x'),
          _photo(2),
          _photo(3, cover: false),
        ]),
        [reelImage('https://local.test/2.jpg')],
      );
    },
  );

  testWidgets(
    'rapid swipes leave only the final six requests, nearest two ready first',
    (tester) async {
      final context = await _mount(tester);
      final items = List.generate(20, (i) => _photo(i));
      final started = <ImageProvider>[];
      final ready = <ImageProvider>[];
      var inFlight = 0;
      var peak = 0;
      final queue = MediaLookahead((image) async {
        started.add(image);
        inFlight++;
        if (inFlight > peak) peak = inFlight;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        inFlight--;
        ready.add(image);
      });
      for (var i = 1; i <= 10; i++) {
        queue.replace(reelImages(context, items.skip(i)));
        await tester.pump(const Duration(milliseconds: 30));
      }
      expect(started, isEmpty);
      await tester.pump(const Duration(milliseconds: 110));
      expect(ready, [
        reelImage('https://local.test/10.jpg'),
        reelImage('https://local.test/11.jpg'),
      ]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(peak, 2);
      expect(started, hasLength(6));
      expect(ready, started);
      queue.replace(reelImages(context, items.skip(10)));
      await tester.pump(const Duration(milliseconds: 200));
      expect(started, hasLength(6));
    },
  );

  testWidgets(
    'replacing or clearing work drops stale queued jobs without duplicating active ones',
    (tester) async {
      final started = <ImageProvider>[];
      final first = Completer<void>();
      final second = Completer<void>();
      final queue = MediaLookahead((image) {
        started.add(image);
        return started.length == 1 ? first.future : second.future;
      });
      const a = NetworkImage('https://local.test/a');
      const b = NetworkImage('https://local.test/b');
      const c = NetworkImage('https://local.test/c');
      const d = NetworkImage('https://local.test/d');
      queue.replace([a, a, b, c]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(started, [a, b]);
      queue.replace([b, d]);
      await tester.pump(const Duration(milliseconds: 100));
      expect(started, [a, b]);
      first.completeError(Exception('image unavailable'));
      await tester.pump();
      expect(started, [a, b, d]);
      queue.replace([c]);
      queue.clear();
      second.complete();
      await tester.pump(const Duration(milliseconds: 200));
      expect(started, [a, b, d]);
    },
  );
}
