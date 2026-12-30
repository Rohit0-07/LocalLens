import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:local_lens/core/services/location_service.dart';
import 'package:local_lens/features/compose/presentation/compose_screen.dart';
import 'package:local_lens/features/compose/presentation/widgets/camera_viewfinder.dart';

import '../../helpers.dart';

class _FakeLocationService implements LocationService {
  @override
  Future<Position?> getCurrentPosition() async => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('report actions stay reachable while the form scrolls', (tester) async {
    tester.view.physicalSize = const Size(320, 620);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...mockOverrides(
            authRepository: FakeAuthRepository(),
            feedRepository: FakeFeedRepository(),
          ),
          locationServiceProvider.overrideWithValue(_FakeLocationService()),
        ],
        child: const MaterialApp(home: ComposeScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final publish = find.byKey(const Key('compose_submit'));
    final draft = find.byKey(const Key('saveAsDraftButton'));
    expect(tester.widget<FilledButton>(publish).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('compose_title')), 'Broken streetlight');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(publish).onPressed, isNotNull);
    final position = tester.getCenter(publish);
    await tester.drag(find.byType(ListView).first, const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(tester.getCenter(publish), position);
    expect(draft.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('Gallery disabled (camera-only capture)', () {
    testWidgets('ComposeScreen renders without openGalleryButton', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...mockOverrides(
              authRepository: FakeAuthRepository(),
              feedRepository: FakeFeedRepository(),
            ),
            locationServiceProvider.overrideWithValue(_FakeLocationService()),
          ],
          child: const MaterialApp(
            home: ComposeScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('openGalleryButton')), findsNothing);
    });

    testWidgets('CameraViewfinder renders without galleryPickerButton',
        (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: CameraViewfinder(),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();

      expect(find.byKey(const Key('galleryPickerButton')), findsNothing);
    });
  });
}
