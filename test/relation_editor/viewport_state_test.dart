import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:oc_manager/features/relation_editor/domain/viewport_state.dart';

void main() {
  group('ViewportState coordinate contract', () {
    test(
      'world <-> screen round-trip holds across scales including negative coords',
      () {
        const scales = [0.25, 1.0, 2.0, 4.0];
        const worldPoints = [
          Offset(-480.5, -320.25),
          Offset.zero,
          Offset(312.75, -90.0),
          Offset(-45.0, 640.0),
        ];

        for (final scale in scales) {
          final vp = ViewportState.clamped(
            translation: const Offset(-135.5, 248.25),
            scale: scale,
          );
          for (final worldPt in worldPoints) {
            final screenPt = vp.worldToScreen(worldPt);
            final backToWorld = vp.screenToWorld(screenPt);
            expect(backToWorld.dx, closeTo(worldPt.dx, 1e-6));
            expect(backToWorld.dy, closeTo(worldPt.dy, 1e-6));
          }
        }
      },
    );

    test('zoomAt preserves the world point under anchorScreen', () {
      const initial = ViewportState(
        translation: Offset(120.0, -80.0),
        scale: 1.0,
      );
      const anchorScreen = Offset(415.0, 265.0);
      final worldBefore = initial.screenToWorld(anchorScreen);

      final zoomedIn = initial.zoomAt(
        anchorScreen: anchorScreen,
        nextScale: 2.5,
      );
      final worldAfterIn = zoomedIn.screenToWorld(anchorScreen);
      expect(worldAfterIn.dx, closeTo(worldBefore.dx, 1e-6));
      expect(worldAfterIn.dy, closeTo(worldBefore.dy, 1e-6));

      final zoomedOut = zoomedIn.zoomAt(
        anchorScreen: anchorScreen,
        nextScale: 0.25,
      );
      final worldAfterOut = zoomedOut.screenToWorld(anchorScreen);
      expect(worldAfterOut.dx, closeTo(worldBefore.dx, 1e-6));
      expect(worldAfterOut.dy, closeTo(worldBefore.dy, 1e-6));
    });

    test(
      'panByScreenDelta shifts translation and world delta scales inversely',
      () {
        const vp = ViewportState(translation: Offset(50.0, 40.0), scale: 2.0);
        final panned = vp.panByScreenDelta(const Offset(-30.0, 20.0));

        expect(panned.translation, equals(const Offset(20.0, 60.0)));
        expect(panned.scale, equals(2.0));
        expect(
          vp.screenDeltaToWorldDelta(const Offset(40.0, -20.0)),
          equals(const Offset(20.0, -10.0)),
        );
      },
    );

    test('clamps zoom scale and sanitizes non-finite inputs', () {
      final low = ViewportState.identity.zoomAt(
        anchorScreen: const Offset(100, 100),
        nextScale: 0.01,
      );
      expect(low.scale, equals(ViewportState.minScale));

      final high = ViewportState.identity.zoomAt(
        anchorScreen: const Offset(100, 100),
        nextScale: 99.0,
      );
      expect(high.scale, equals(ViewportState.maxScale));

      final sanitized = ViewportState.fromPersisted(
        x: double.nan,
        y: double.infinity,
        scale: -2.0,
      );
      expect(sanitized, equals(ViewportState.identity));

      expect(
        () => ViewportState.clamped(
          translation: const Offset(double.nan, 0),
          scale: 1.0,
        ),
        throwsArgumentError,
      );
      expect(
        () => ViewportState.identity.zoomAt(
          anchorScreen: Offset.zero,
          nextScale: double.infinity,
        ),
        throwsArgumentError,
      );
    });

    test(
      'fitBounds handles negative bounds, single point, empty, and zero viewport',
      () {
        const viewport = Size(1000, 700);
        const negBounds = Rect.fromLTRB(-600, -400, -100, -100);
        final fitted = ViewportState.fitBounds(
          contentBounds: negBounds,
          viewportSize: viewport,
        );
        final centerOnScreen = fitted.worldToScreen(negBounds.center);
        expect(centerOnScreen.dx, closeTo(500.0, 1e-4));
        expect(centerOnScreen.dy, closeTo(350.0, 1e-4));

        // Single-point bounds (width == 0, height == 0) must not divide by zero
        final singlePt = ViewportState.fitBounds(
          contentBounds: const Rect.fromLTWH(-200, -150, 0, 0),
          viewportSize: viewport,
        );
        expect(singlePt.scale.isFinite, isTrue);
        expect(
          singlePt.worldToScreen(const Offset(-200, -150)).dx,
          closeTo(500.0, 1e-4),
        );

        expect(
          ViewportState.fitBounds(contentBounds: null, viewportSize: viewport),
          equals(ViewportState.identity),
        );
        expect(
          ViewportState.fitBounds(
            contentBounds: negBounds,
            viewportSize: Size.zero,
          ),
          equals(ViewportState.identity),
        );
      },
    );
  });
}
