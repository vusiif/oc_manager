import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// A [Draggable] for items inside scrollable lists.
///
/// On phones and tablets the drag starts after a long press, so that swiping
/// over an item still scrolls the list. Elsewhere it starts immediately.
class OcDraggable<T extends Object> extends Draggable<T> {
  const OcDraggable({
    super.key,
    required super.child,
    required super.feedback,
    super.data,
    super.childWhenDragging,
  });

  @override
  MultiDragGestureRecognizer createRecognizer(
    GestureMultiDragStartCallback onStart,
  ) {
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.fuchsia:
        return DelayedMultiDragGestureRecognizer()
          ..onStart = (position) {
            final drag = onStart(position);
            if (drag != null) HapticFeedback.selectionClick();
            return drag;
          };
      case TargetPlatform.linux:
      case TargetPlatform.macOS:
      case TargetPlatform.windows:
        return super.createRecognizer(onStart);
    }
  }
}
