import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../application/relation_editor_controller.dart';
import '../../domain/editor_state.dart';

/// Handles keyboard shortcuts for [RelationEditorPage] while deferring cleanly
/// whenever an [EditableText] has primary focus.
class RelationShortcutHandler {
  final RelationEditorController Function() readController;
  final bool Function() isFullscreen;
  final VoidCallback onExitFullscreen;
  final VoidCallback onFocusLibrarySearch;
  final VoidCallback onFitToContent;
  final Future<void> Function() onDeleteSelectedEdges;

  const RelationShortcutHandler({
    required this.readController,
    required this.isFullscreen,
    required this.onExitFullscreen,
    required this.onFocusLibrarySearch,
    required this.onFitToContent,
    required this.onDeleteSelectedEdges,
  });

  bool _isEditingText() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  KeyEventResult handleKeyEvent(FocusNode node, KeyEvent event) {
    if (_isEditingText()) {
      return KeyEventResult.ignored;
    }

    final controller = readController();

    if (event.logicalKey == LogicalKeyboardKey.space) {
      controller.interactionController.setSpacePressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.shiftLeft ||
        event.logicalKey == LogicalKeyboardKey.shiftRight) {
      controller.interactionController.setShiftPressed(
        event is KeyDownEvent || event is KeyRepeatEvent,
      );
      return KeyEventResult.ignored;
    }

    if (event is! KeyDownEvent) {
      return KeyEventResult.ignored;
    }

    final ctrlOrMeta =
        HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final shift = HardwareKeyboard.instance.isShiftPressed;

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (controller.interactionController.isInteracting ||
          controller.renderNotifier.value.session.pendingConnectSourceNodeId !=
              null) {
        controller.interactionController.cancelActiveInteraction();
      } else if (isFullscreen()) {
        onExitFullscreen();
      } else {
        controller.interactionController.clearSelection();
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyZ) {
      if (shift) {
        unawaited(controller.redo());
      } else {
        unawaited(controller.undo());
      }
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyY) {
      unawaited(controller.redo());
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyA) {
      controller.interactionController.selectAll();
      return KeyEventResult.handled;
    }

    if (ctrlOrMeta && event.logicalKey == LogicalKeyboardKey.keyF) {
      onFocusLibrarySearch();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      if (controller.renderNotifier.value.session.selectedNodeIds.isNotEmpty) {
        unawaited(controller.removeSelectedNodes());
      } else if (controller.selectedEdges.isNotEmpty) {
        unawaited(onDeleteSelectedEdges());
      }
      return KeyEventResult.handled;
    }

    if (!ctrlOrMeta) {
      if (event.logicalKey == LogicalKeyboardKey.keyF) {
        onFitToContent();
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyV) {
        controller.interactionController.setToolMode(EditorToolMode.select);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyH) {
        controller.interactionController.setToolMode(EditorToolMode.pan);
        return KeyEventResult.handled;
      }
      if (event.logicalKey == LogicalKeyboardKey.keyC &&
          !controller.document.isWorldLocked) {
        controller.interactionController.setToolMode(EditorToolMode.connect);
        return KeyEventResult.handled;
      }
    }

    return KeyEventResult.ignored;
  }
}
