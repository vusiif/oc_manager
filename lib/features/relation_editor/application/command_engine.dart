import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../core/services/world_lock_guard.dart';
import '../domain/graph_document.dart';
import 'graph_command.dart';
import 'graph_repository.dart';

/// Outcome of dispatching, undoing, or redoing a [GraphCommand].
@immutable
class CommandResult {
  final bool succeeded;
  final bool skippedNoOp;
  final bool staleSession;
  final Object? error;
  final String? message;

  const CommandResult._({
    required this.succeeded,
    this.skippedNoOp = false,
    this.staleSession = false,
    this.error,
    this.message,
  });

  const CommandResult.ok() : this._(succeeded: true);

  const CommandResult.noOp() : this._(succeeded: false, skippedNoOp: true);

  const CommandResult.stale() : this._(succeeded: false, staleSession: true);

  factory CommandResult.failure(Object error, [String? message]) {
    return CommandResult._(
      succeeded: false,
      error: error,
      message: message ?? error.toString(),
    );
  }
}

/// Serialized, commit-after-persistence Undo/Redo command engine.
///
/// Guarantees:
/// - Writes execute serially on a per-session queue.
/// - History stack pointers ONLY advance after repository persistence succeeds.
/// - Failed commands or failed Undo/Redo preserve stack integrity and trigger rollback.
/// - Session/canvas switches increment [_generation] to discard stale completions.
class CommandEngine extends ChangeNotifier {
  static const int defaultMaxHistorySize = 100;

  final GraphRepository _repository;
  final int maxHistorySize;

  final List<GraphCommand> _undoStack = [];
  final List<GraphCommand> _redoStack = [];
  Future<void> _tail = Future<void>.value();

  int _worldId = 0;
  int _canvasId = 0;
  int _generation = 0;
  bool _isDisposed = false;

  CommandEngine({
    required GraphRepository repository,
    this.maxHistorySize = defaultMaxHistorySize,
  }) : _repository = repository;

  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;
  int get undoCount => _undoStack.length;
  int get redoCount => _redoStack.length;
  String? get undoLabel => _undoStack.isNotEmpty ? _undoStack.last.label : null;
  String? get redoLabel => _redoStack.isNotEmpty ? _redoStack.last.label : null;

  void bindSession({
    required int worldId,
    required int canvasId,
    required int generation,
  }) {
    _worldId = worldId;
    _canvasId = canvasId;
    _generation = generation;
    _undoStack.clear();
    _redoStack.clear();
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  Future<CommandResult> dispatch({
    required GraphCommand command,
    required int sessionGeneration,
    required GraphDocument Function() readDocument,
    required void Function(GraphDocument nextDoc) onCommit,
    VoidCallback? onRollback,
  }) {
    return _enqueue(() async {
      if (_isStale(sessionGeneration, command.worldId, command.canvasId)) {
        onRollback?.call();
        return const CommandResult.stale();
      }
      if (command.isNoOp) {
        onRollback?.call();
        return const CommandResult.noOp();
      }

      final currentDoc = readDocument();
      if (currentDoc.isWorldLocked) {
        onRollback?.call();
        return CommandResult.failure(
          WorldLockedException(
            worldId: currentDoc.worldId,
            worldName: currentDoc.worldName,
          ),
        );
      }

      try {
        await command.execute(_repository);
      } catch (e) {
        onRollback?.call();
        return CommandResult.failure(e);
      }

      if (_isStale(sessionGeneration, command.worldId, command.canvasId)) {
        return const CommandResult.stale();
      }

      onCommit(command.applyToDocument(readDocument()));
      _undoStack.add(command);
      if (_undoStack.length > maxHistorySize) {
        _undoStack.removeAt(0);
      }
      _redoStack.clear();
      _safeNotify();
      return const CommandResult.ok();
    });
  }

  Future<CommandResult> undo({
    required int sessionGeneration,
    required GraphDocument Function() readDocument,
    void Function(GraphDocument nextDoc)? onCommit,
    void Function(GraphDocument nextDoc, GraphCommand command)?
    onCommitWithCommand,
  }) {
    assert(onCommit != null || onCommitWithCommand != null);
    return _enqueue(() async {
      if (_undoStack.isEmpty) {
        return const CommandResult.noOp();
      }
      final cmd = _undoStack.last;
      if (_isStale(sessionGeneration, cmd.worldId, cmd.canvasId)) {
        return const CommandResult.stale();
      }

      final currentDoc = readDocument();
      if (currentDoc.isWorldLocked) {
        return CommandResult.failure(
          WorldLockedException(
            worldId: currentDoc.worldId,
            worldName: currentDoc.worldName,
          ),
        );
      }

      try {
        await cmd.undo(_repository);
      } catch (e) {
        return CommandResult.failure(e);
      }

      if (_isStale(sessionGeneration, cmd.worldId, cmd.canvasId)) {
        return const CommandResult.stale();
      }

      _undoStack.removeLast();
      _redoStack.add(cmd);
      if (_redoStack.length > maxHistorySize) {
        _redoStack.removeAt(0);
      }
      final nextDoc = cmd.revertOnDocument(readDocument());
      if (onCommitWithCommand != null) {
        onCommitWithCommand(nextDoc, cmd);
      } else {
        onCommit!(nextDoc);
      }
      _safeNotify();
      return const CommandResult.ok();
    });
  }

  Future<CommandResult> redo({
    required int sessionGeneration,
    required GraphDocument Function() readDocument,
    void Function(GraphDocument nextDoc)? onCommit,
    void Function(GraphDocument nextDoc, GraphCommand command)?
    onCommitWithCommand,
  }) {
    assert(onCommit != null || onCommitWithCommand != null);
    return _enqueue(() async {
      if (_redoStack.isEmpty) {
        return const CommandResult.noOp();
      }
      final cmd = _redoStack.last;
      if (_isStale(sessionGeneration, cmd.worldId, cmd.canvasId)) {
        return const CommandResult.stale();
      }

      final currentDoc = readDocument();
      if (currentDoc.isWorldLocked) {
        return CommandResult.failure(
          WorldLockedException(
            worldId: currentDoc.worldId,
            worldName: currentDoc.worldName,
          ),
        );
      }

      try {
        await cmd.execute(_repository);
      } catch (e) {
        return CommandResult.failure(e);
      }

      if (_isStale(sessionGeneration, cmd.worldId, cmd.canvasId)) {
        return const CommandResult.stale();
      }

      _redoStack.removeLast();
      _undoStack.add(cmd);
      if (_undoStack.length > maxHistorySize) {
        _undoStack.removeAt(0);
      }
      final nextDoc = cmd.applyToDocument(readDocument());
      if (onCommitWithCommand != null) {
        onCommitWithCommand(nextDoc, cmd);
      } else {
        onCommit!(nextDoc);
      }
      _safeNotify();
      return const CommandResult.ok();
    });
  }

  Future<void> waitForIdle() => _tail;

  Future<T> _enqueue<T>(Future<T> Function() task) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        completer.complete(await task());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  bool _isStale(int sessionGeneration, int worldId, int canvasId) {
    return _isDisposed ||
        sessionGeneration != _generation ||
        worldId != _worldId ||
        canvasId != _canvasId;
  }

  void _safeNotify() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    _undoStack.clear();
    _redoStack.clear();
    super.dispose();
  }
}
