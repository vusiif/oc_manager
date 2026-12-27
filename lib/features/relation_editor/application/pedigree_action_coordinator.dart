import 'dart:ui';

import '../../../data/database/app_database.dart';
import '../analysis/family_pedigree_layout.dart';
import '../domain/editor_state.dart';
import '../domain/graph_document.dart';
import 'canvas_management_coordinator.dart' show RelationControllerHost;
import 'command_engine.dart';
import 'graph_command.dart';

/// Handles pedigree-specific layout, alias toggles/persistence, initial family
/// canvas population, and atomic multi-step quick relative actions.
class PedigreeActionCoordinator {
  final RelationControllerHost _host;

  PedigreeActionCoordinator(this._host);

  void setEnablePedigreeAliases(bool enabled) {
    if (_host.isDisposed) return;
    final current = _host.renderNotifier.value;
    if (current.session.enablePedigreeAliases == enabled) return;
    _host.renderNotifier.value = current.copyWith(
      session: current.session.copyWith(enablePedigreeAliases: enabled),
    );
  }

  void toggleForcedAliasCharacter(int characterId) {
    if (_host.isDisposed) return;
    final current = _host.renderNotifier.value;
    final nextForced = Set<int>.from(current.session.forcedAliasCharacterIds);
    if (!nextForced.remove(characterId)) {
      nextForced.add(characterId);
    }
    _host.renderNotifier.value = current.copyWith(
      session: current.session.copyWith(
        forcedAliasCharacterIds: nextForced,
        enablePedigreeAliases: nextForced.isNotEmpty
            ? true
            : current.session.enablePedigreeAliases,
      ),
    );
  }

  /// Organizes all family members into top-down generations and updates alias
  /// coordinates in a single atomic Undo/Redo step.
  Future<CommandResult> applyFamilyPedigreeLayout() async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }

    final current = _host.renderNotifier.value;
    final doc = current.document;
    final session = current.session;

    final targetIds = <int>{...doc.nodes.keys};
    if (_host.workspaceMode == GraphWorkspaceMode.family) {
      for (final edge in doc.workspaceEdges) {
        targetIds.add(edge.fromCharacterId);
        targetIds.add(edge.toCharacterId);
      }
    }
    final charMap = {for (final c in doc.allCharacters) c.id: c};
    final targetChars = <Character>[
      for (final id in targetIds)
        if (charMap[id] != null) charMap[id]!,
    ];
    if (targetChars.isEmpty) return const CommandResult.noOp();

    final targetEdges = doc.workspaceEdges
        .where(
          (e) =>
              targetIds.contains(e.fromCharacterId) &&
              targetIds.contains(e.toCharacterId),
        )
        .toList(growable: false);

    final currentCenter =
        doc.computeContentBounds()?.center ?? const Offset(600.0, 260.0);
    final fullLayout = FamilyPedigreeLayoutEngine.computeFullLayout(
      characters: targetChars,
      edges: targetEdges,
      origin: Offset(currentCenter.dx, 260.0),
      enablePedigreeAliases: session.enablePedigreeAliases,
      forcedAliasCharacterIds: session.forcedAliasCharacterIds,
    );

    final subCommands = <GraphCommand>[];
    final previousPositions = <int, Offset>{};
    final nextPositions = <int, Offset>{};

    for (final c in targetChars) {
      final targetPos = fullLayout.nodePositions[c.id];
      if (targetPos == null) continue;
      final existing = doc.nodes[c.id];
      if (existing == null) {
        subCommands.add(
          PlaceNodeCommand(
            worldId: _host.worldId,
            canvasId: _host.canvasId,
            node: GraphNodeData(
              characterId: c.id,
              name: c.name,
              gender: c.gender,
              avatarPath: c.avatarPath,
              status: c.status,
              position: targetPos,
            ),
          ),
        );
      } else {
        previousPositions[c.id] = existing.position;
        nextPositions[c.id] = targetPos;
      }
    }

    if (nextPositions.isNotEmpty) {
      subCommands.add(
        MoveNodesCommand(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          previousPositions: previousPositions,
          nextPositions: nextPositions,
          label: '一键代际整理',
        ),
      );
    }

    subCommands.add(
      UpdateAliasPositionsCommand(
        worldId: _host.worldId,
        canvasId: _host.canvasId,
        previousAliasPositions: session.aliasPositions,
        nextAliasPositions: fullLayout.aliasPositions,
        readCurrentFilter: () => _host.renderNotifier.value.session.filter,
        label: '一键代际整理',
      ),
    );

    final composite = CompositeGraphCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      commands: subCommands,
      label: '一键代际整理',
    );
    if (composite.isNoOp) {
      return const CommandResult.noOp();
    }
    return _host.dispatchCommand(composite);
  }

  Future<GraphDocument> populateInitialFamilyCanvas(GraphDocument doc) async {
    final involvedIds = <int>{};
    for (final edge in doc.workspaceEdges) {
      involvedIds.add(edge.fromCharacterId);
      involvedIds.add(edge.toCharacterId);
    }
    final involvedChars = doc.allCharacters
        .where((c) => involvedIds.contains(c.id))
        .toList(growable: false);
    if (involvedChars.isEmpty) return doc;

    final fullLayout = FamilyPedigreeLayoutEngine.computeFullLayout(
      characters: involvedChars,
      edges: doc.workspaceEdges,
      enablePedigreeAliases: true,
    );
    final positions = fullLayout.nodePositions;

    if (!doc.isWorldLocked && doc.canvasId > 0) {
      await _host.repository.batchUpsertNodePositions(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        positions: positions,
      );
      if (fullLayout.aliasPositions.isNotEmpty) {
        await _host.repository.saveFilterConfig(
          worldId: doc.worldId,
          canvasId: doc.canvasId,
          filterConfigJson: EditorFilterState.encodeCanvasConfigJson(
            EditorFilterState.fromFilterConfigJson(doc.initialFilterConfigJson),
            fullLayout.aliasPositions,
          ),
        );
      }
      return _host.repository.loadDocument(
        worldId: doc.worldId,
        canvasId: doc.canvasId,
        workspaceMode: _host.workspaceMode,
      );
    }

    final injectedNodes = <int, GraphNodeData>{
      for (final c in involvedChars)
        if (positions[c.id] != null)
          c.id: GraphNodeData(
            characterId: c.id,
            name: c.name,
            gender: c.gender,
            avatarPath: c.avatarPath,
            status: c.status,
            position: positions[c.id]!,
          ),
    };
    return doc.copyWith(nodes: injectedNodes);
  }

  /// Auto-places any unplaced parents above [childId], creates the family group
  /// (and optional spouse edge) in one atomic undoable command.
  ///
  /// [newCharacters] were created for this action: they are undone with it and
  /// discarded if it fails.
  Future<CommandResult> quickAddParents({
    required int childId,
    required List<int> parentIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
    bool alsoCreateSpouse = false,
    List<Character> newCharacters = const [],
  }) => _discardOnFailure(
    newCharacters,
    () => _quickAddParents(
      childId: childId,
      parentIds: parentIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
      alsoCreateSpouse: alsoCreateSpouse,
      newCharacters: newCharacters,
    ),
  );

  Future<CommandResult> _quickAddParents({
    required int childId,
    required List<int> parentIds,
    required String relationType,
    required String? note,
    required bool allowSelfLoop,
    required bool alsoCreateSpouse,
    required List<Character> newCharacters,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final doc = _host.renderNotifier.value.document;
    final anchor = doc.nodes[childId]?.position ?? const Offset(600.0, 260.0);

    final subCommands = <GraphCommand>[
      ..._createdCharacterCommands(newCharacters),
      ..._buildAutoPlaceCommands(
        doc: doc,
        characterIds: parentIds,
        anchor: anchor,
        placement: RelativePlacement.above,
      ),
    ];

    final familyCmd = CreateFamilyGroupCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      parentIds: parentIds,
      childIds: [childId],
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
    subCommands.add(familyCmd);

    if (alsoCreateSpouse && parentIds.length == 2) {
      final spouseCmd = _buildMissingSpouseCommand(
        doc,
        parentIds[0],
        parentIds[1],
      );
      if (spouseCmd != null) {
        subCommands.add(spouseCmd);
      }
    }

    final cmd = subCommands.length == 1
        ? subCommands.single
        : CompositeGraphCommand(
            worldId: _host.worldId,
            canvasId: _host.canvasId,
            commands: subCommands,
            label: '快捷添加父母',
          );

    final res = await _host.dispatchCommand(cmd);
    if (res.succeeded &&
        familyCmd.createdEdges.isNotEmpty &&
        !_host.isDisposed) {
      final current = _host.renderNotifier.value;
      _host.renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {
            for (final e in familyCmd.createdEdges) e.relationId,
          },
          selectedFamilyGroupKey: familyCmd.createdEdges.first.relationGroupId,
        ),
      );
    }
    return res;
  }

  /// Auto-places any unplaced children below [parentIds] and creates the family
  /// group in one atomic undoable command.
  ///
  /// [newCharacters] were created for this action: they are undone with it and
  /// discarded if it fails.
  Future<CommandResult> quickAddChildren({
    required List<int> parentIds,
    required List<int> childIds,
    String relationType = '亲子',
    String? note,
    bool allowSelfLoop = false,
    List<Character> newCharacters = const [],
  }) => _discardOnFailure(
    newCharacters,
    () => _quickAddChildren(
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
      newCharacters: newCharacters,
    ),
  );

  Future<CommandResult> _quickAddChildren({
    required List<int> parentIds,
    required List<int> childIds,
    required String relationType,
    required String? note,
    required bool allowSelfLoop,
    required List<Character> newCharacters,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final doc = _host.renderNotifier.value.document;
    final placedParentPositions = [
      for (final pid in parentIds)
        if (doc.nodes[pid] != null) doc.nodes[pid]!.position,
    ];
    final anchor = placedParentPositions.isEmpty
        ? const Offset(600.0, 260.0)
        : placedParentPositions.reduce((a, b) => a + b) /
              placedParentPositions.length.toDouble();

    final subCommands = <GraphCommand>[
      ..._createdCharacterCommands(newCharacters),
      ..._buildAutoPlaceCommands(
        doc: doc,
        characterIds: childIds,
        anchor: anchor,
        placement: RelativePlacement.below,
      ),
    ];

    final familyCmd = CreateFamilyGroupCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      parentIds: parentIds,
      childIds: childIds,
      relationType: relationType,
      note: note,
      allowSelfLoop: allowSelfLoop,
    );
    subCommands.add(familyCmd);

    final cmd = subCommands.length == 1
        ? subCommands.single
        : CompositeGraphCommand(
            worldId: _host.worldId,
            canvasId: _host.canvasId,
            commands: subCommands,
            label: '快捷添加子女',
          );

    final res = await _host.dispatchCommand(cmd);
    if (res.succeeded &&
        familyCmd.createdEdges.isNotEmpty &&
        !_host.isDisposed) {
      final current = _host.renderNotifier.value;
      _host.renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {
            for (final e in familyCmd.createdEdges) e.relationId,
          },
          selectedFamilyGroupKey: familyCmd.createdEdges.first.relationGroupId,
        ),
      );
    }
    return res;
  }

  /// Auto-places an unplaced spouse beside [characterId] and creates the spouse
  /// relation in one atomic undoable command.
  ///
  /// [newCharacters] were created for this action: they are undone with it and
  /// discarded if it fails.
  Future<CommandResult> quickAddSpouse({
    required int characterId,
    required int spouseId,
    String relationType = '配偶',
    String? note,
    List<Character> newCharacters = const [],
  }) => _discardOnFailure(
    newCharacters,
    () => _quickAddSpouse(
      characterId: characterId,
      spouseId: spouseId,
      relationType: relationType,
      note: note,
      newCharacters: newCharacters,
    ),
  );

  Future<CommandResult> _quickAddSpouse({
    required int characterId,
    required int spouseId,
    required String relationType,
    required String? note,
    required List<Character> newCharacters,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) {
      return const CommandResult.noOp();
    }
    final doc = _host.renderNotifier.value.document;
    final anchor =
        doc.nodes[characterId]?.position ?? const Offset(600.0, 260.0);

    final subCommands = <GraphCommand>[
      ..._createdCharacterCommands(newCharacters),
      ..._buildAutoPlaceCommands(
        doc: doc,
        characterIds: [spouseId],
        anchor: anchor,
        placement: RelativePlacement.beside,
      ),
    ];

    final relCmd = CreateRelationCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      fromCharacterId: characterId,
      toCharacterId: spouseId,
      relationType: relationType,
      isBidirectional: true,
      note: note,
    );
    subCommands.add(relCmd);

    final cmd = subCommands.length == 1
        ? subCommands.single
        : CompositeGraphCommand(
            worldId: _host.worldId,
            canvasId: _host.canvasId,
            commands: subCommands,
            label: '快捷添加配偶',
          );

    final res = await _host.dispatchCommand(cmd);
    if (res.succeeded && relCmd.createdEdge != null && !_host.isDisposed) {
      final current = _host.renderNotifier.value;
      _host.renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {relCmd.createdEdge!.relationId},
          clearSelectedFamilyGroup: true,
        ),
      );
    }
    return res;
  }

  List<GraphCommand> _createdCharacterCommands(List<Character> characters) => [
    for (final character in characters)
      CreatedCharacterCommand(
        worldId: _host.worldId,
        canvasId: _host.canvasId,
        character: character,
      ),
  ];

  /// Runs [action] and, if it does not succeed, removes the [created]
  /// characters again so that no unconnected character is left behind.
  Future<CommandResult> _discardOnFailure(
    List<Character> created,
    Future<CommandResult> Function() action,
  ) async {
    final result = await action();
    if (result.succeeded || created.isEmpty) return result;

    final removedIds = <int>{};
    for (final character in created) {
      try {
        final removed = await _host.runInternalWrite(
          () => _host.repository.removeCharacterIfUntouched(
            worldId: character.worldId,
            character: character,
          ),
        );
        if (removed) removedIds.add(character.id);
      } catch (_) {
        // The failure of [action] was already reported; keep the character.
      }
    }
    if (_host.isDisposed || removedIds.isEmpty) return result;
    final latest = _host.renderNotifier.value;
    _host.renderNotifier.value = latest.copyWith(
      document: latest.document.copyWith(
        allCharacters: [
          for (final c in latest.document.allCharacters)
            if (!removedIds.contains(c.id)) c,
        ],
        revision: latest.document.revision + 1,
      ),
    );
    return result;
  }

  /// Creates a new character in the world database and refreshes
  /// `document.allCharacters` without placing it on the canvas yet, so callers
  /// can combine placement and relation creation into a single undoable step.
  Future<Character?> createCharacterInWorld({
    required String name,
    required String gender,
    String? avatarPath,
    int status = 0,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) return null;
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) return null;

    final Character created;
    try {
      created = await _host.runInternalWrite(
        () => _host.repository.createCharacter(
          worldId: _host.worldId,
          name: trimmedName,
          gender: gender.trim(),
          avatarPath: avatarPath,
          status: status,
        ),
      );
    } catch (e) {
      if (!_host.isDisposed) {
        _host.reportFeedback('创建人物失败：$e', isError: true);
      }
      return null;
    }
    if (_host.isDisposed) return null;

    final latest = _host.renderNotifier.value;
    final updatedChars = [
      for (final c in latest.document.allCharacters)
        if (c.id != created.id) c,
      created,
    ];
    _host.renderNotifier.value = latest.copyWith(
      document: latest.document.copyWith(
        allCharacters: updatedChars,
        revision: latest.document.revision + 1,
      ),
    );
    return created;
  }

  /// Creates a new character directly from the pedigree editor and places it
  /// at a collision-free position relative to [anchorCharacterId].
  Future<Character?> createCharacterAndPlace({
    required String name,
    required String gender,
    required int anchorCharacterId,
    required RelativePlacement placement,
  }) async {
    final created = await createCharacterInWorld(name: name, gender: gender);
    if (_host.isDisposed || created == null) return null;

    final latest = _host.renderNotifier.value;
    final anchor =
        latest.document.nodes[anchorCharacterId]?.position ??
        const Offset(600.0, 260.0);
    final pos = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: 1,
      placement: placement,
      existingPositions: latest.document.nodes.values.map((n) => n.position),
    ).first;

    final command = CompositeGraphCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      label: '新建人物「${created.name}」',
      commands: [
        ..._createdCharacterCommands([created]),
        PlaceNodeCommand(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          node: GraphNodeData(
            characterId: created.id,
            name: created.name,
            gender: created.gender,
            avatarPath: created.avatarPath,
            status: created.status,
            position: pos,
          ),
        ),
      ],
    );
    final res = await _discardOnFailure(
      [created],
      () => _host.dispatchCommand(command, selectIdsAfterCommit: {created.id}),
    );
    return res.succeeded ? created : null;
  }

  /// Creates a distinct gendered form node sharing the character's identity
  /// via a bidirectional `性转` edge and places it beside [sourceCharacterId]
  /// in a single undoable canvas command.
  Future<Character?> createGenderbendForm({
    required int sourceCharacterId,
    required String targetGender,
    String? customName,
    bool copyAvatar = false,
  }) async {
    if (_host.isDisposed || !_host.ensureWritableCanvas()) return null;
    final currentDoc = _host.renderNotifier.value.document;
    final source = currentDoc.allCharacters
        .where((c) => c.id == sourceCharacterId)
        .firstOrNull;
    if (source == null) return null;

    final effectiveName = (customName != null && customName.trim().isNotEmpty)
        ? customName.trim()
        : source.name;

    final created = await createCharacterInWorld(
      name: effectiveName,
      gender: targetGender,
      avatarPath: copyAvatar ? source.avatarPath : null,
      status: source.status,
    );
    if (_host.isDisposed || created == null) return null;

    final latest = _host.renderNotifier.value;
    final anchor =
        latest.document.nodes[sourceCharacterId]?.position ??
        const Offset(600.0, 260.0);
    final pos = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: 1,
      placement: RelativePlacement.beside,
      existingPositions: latest.document.nodes.values.map((n) => n.position),
    ).first;

    final composite = CompositeGraphCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      label: '生成性转形态「${created.name}」',
      commands: [
        ..._createdCharacterCommands([created]),
        PlaceNodeCommand(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          node: GraphNodeData(
            characterId: created.id,
            name: created.name,
            gender: created.gender,
            avatarPath: created.avatarPath,
            status: created.status,
            position: pos,
          ),
        ),
        CreateRelationCommand(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          fromCharacterId: sourceCharacterId,
          toCharacterId: created.id,
          relationType: '性转',
          isBidirectional: true,
        ),
      ],
    );

    final res = await _discardOnFailure(
      [created],
      () =>
          _host.dispatchCommand(composite, selectIdsAfterCommit: {created.id}),
    );
    if (!res.succeeded) return null;

    if (!_host.isDisposed) {
      final afterRel = _host.renderNotifier.value;
      _host.renderNotifier.value = afterRel.copyWith(
        session: afterRel.session.copyWith(
          selectedNodeIds: {created.id},
          selectedEdgeIds: const {},
          clearSelectedFamilyGroup: true,
        ),
      );
      _host.reportFeedback(
        '已生成同源性转节点「${created.name}${created.gender.isNotEmpty ? " (${created.gender})" : ""}」',
      );
    }
    return created;
  }

  /// Creates a direct self-loop parent-child relation (`A → A`).
  Future<CommandResult> quickAddSelfLoop({
    required int characterId,
    required String relationType,
    String? note,
  }) async {
    final cmd = CreateRelationCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      fromCharacterId: characterId,
      toCharacterId: characterId,
      relationType: relationType,
      isBidirectional: false,
      note: note,
      allowSelfLoop: true,
    );
    final res = await _host.dispatchCommand(cmd);
    if (res.succeeded && cmd.createdEdge != null && !_host.isDisposed) {
      final current = _host.renderNotifier.value;
      _host.renderNotifier.value = current.copyWith(
        session: current.session.copyWith(
          selectedNodeIds: const {},
          selectedEdgeIds: {cmd.createdEdge!.relationId},
          clearSelectedFamilyGroup: true,
        ),
      );
    }
    return res;
  }

  Future<void> handleMoveNodesAndAliasesCommit(
    Map<int, Offset> previousPositions,
    Map<int, Offset> nextPositions,
    Map<String, Offset> aliasUpdates,
  ) async {
    if (_host.isDisposed) return;
    final current = _host.renderNotifier.value;
    if (_host.canvasId <= 0 ||
        current.document.isWorldLocked ||
        current.session.isReadOnly) {
      _host.renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(
          nodePositionOverrides: const {},
          aliasPositionOverrides: const {},
        ),
      );
      return;
    }

    final moveCmd = MoveNodesCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      previousPositions: previousPositions,
      nextPositions: nextPositions,
    );
    final mergedAliases = <String, Offset>{
      ...current.session.aliasPositions,
      ...aliasUpdates,
    };
    final aliasCmd = UpdateAliasPositionsCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      previousAliasPositions: current.session.aliasPositions,
      nextAliasPositions: mergedAliases,
      readCurrentFilter: () => _host.renderNotifier.value.session.filter,
      label: moveCmd.label,
    );

    final composite = CompositeGraphCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      commands: [moveCmd, aliasCmd],
      label: moveCmd.label,
    );
    if (composite.isNoOp) {
      _host.clearNodePositionOverrides();
      return;
    }
    await _host.dispatchCommand(composite);
  }

  Future<void> handleMoveAliasesCommit(Map<String, Offset> updates) async {
    if (_host.isDisposed || updates.isEmpty) return;
    final current = _host.renderNotifier.value;
    final merged = <String, Offset>{
      ...current.session.aliasPositions,
      ...updates,
    };

    if (_host.canvasId <= 0 ||
        current.document.isWorldLocked ||
        current.session.isReadOnly) {
      _host.renderNotifier.value = current.copyWith(
        transient: current.transient.copyWith(aliasPositionOverrides: const {}),
      );
      return;
    }

    final cmd = UpdateAliasPositionsCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      previousAliasPositions: current.session.aliasPositions,
      nextAliasPositions: merged,
      readCurrentFilter: () => _host.renderNotifier.value.session.filter,
    );
    final res = await _host.dispatchCommand(cmd);
    if (!_host.isDisposed) {
      final latest = _host.renderNotifier.value;
      if (latest.transient.aliasPositionOverrides.isNotEmpty) {
        _host.renderNotifier.value = latest.copyWith(
          transient: latest.transient.copyWith(
            aliasPositionOverrides: const {},
          ),
        );
      }
      if (!res.succeeded && !res.skippedNoOp && !res.staleSession) {
        _host.reportFeedback(
          '保存分身节点位置失败：${res.message ?? res.error}',
          isError: true,
        );
      }
    }
  }

  List<PlaceNodeCommand> _buildAutoPlaceCommands({
    required GraphDocument doc,
    required List<int> characterIds,
    required Offset anchor,
    required RelativePlacement placement,
  }) {
    final charMap = {for (final c in doc.allCharacters) c.id: c};
    final toPlace = <Character>[];
    for (final id in characterIds.toSet()) {
      if (!doc.nodes.containsKey(id) && charMap[id] != null) {
        toPlace.add(charMap[id]!);
      }
    }
    if (toPlace.isEmpty) return const [];

    final positions = FamilyPedigreeLayoutEngine.suggestRelativePositions(
      anchor: anchor,
      count: toPlace.length,
      placement: placement,
      existingPositions: doc.nodes.values.map((n) => n.position),
    );
    return [
      for (int i = 0; i < toPlace.length; i++)
        PlaceNodeCommand(
          worldId: _host.worldId,
          canvasId: _host.canvasId,
          node: GraphNodeData(
            characterId: toPlace[i].id,
            name: toPlace[i].name,
            gender: toPlace[i].gender,
            avatarPath: toPlace[i].avatarPath,
            status: toPlace[i].status,
            position: positions[i],
          ),
        ),
    ];
  }

  CreateRelationCommand? _buildMissingSpouseCommand(
    GraphDocument doc,
    int a,
    int b,
  ) {
    if (a == b) return null;
    final exists = doc.workspaceEdges.any(
      (e) =>
          e.isSpouseEdge &&
          ((e.fromCharacterId == a && e.toCharacterId == b) ||
              (e.fromCharacterId == b && e.toCharacterId == a)),
    );
    if (exists) return null;
    return CreateRelationCommand(
      worldId: _host.worldId,
      canvasId: _host.canvasId,
      fromCharacterId: a,
      toCharacterId: b,
      relationType: '配偶',
      isBidirectional: true,
    );
  }
}
