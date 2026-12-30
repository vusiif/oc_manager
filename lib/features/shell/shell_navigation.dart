import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/consistency/consistency_models.dart';
import 'app_shell_chrome.dart';

/// A place inside a world: a tab, or one item in it.
class ShellTarget {
  final int worldId;
  final WorldTab tab;
  final int? characterId;
  final int? loreId;
  final int? eventId;
  final int? workId;
  final int? sceneId;

  /// Opens the family tree instead of the relation graph ([WorldTab.rel]).
  final bool familyTree;

  /// Opens the network view instead of the list ([WorldTab.lore]).
  final bool loreNetwork;

  /// Opens the empty form of [tab]: a new character or a new lore entry.
  final bool create;

  const ShellTarget.tab(
    this.worldId,
    this.tab, {
    this.familyTree = false,
    this.loreNetwork = false,
  }) : characterId = null,
       loreId = null,
       eventId = null,
       workId = null,
       sceneId = null,
       create = false;

  const ShellTarget.character(this.worldId, int this.characterId)
    : tab = WorldTab.people,
      loreId = null,
      eventId = null,
      workId = null,
      sceneId = null,
      familyTree = false,
      loreNetwork = false,
      create = false;

  const ShellTarget.lore(this.worldId, int this.loreId)
    : tab = WorldTab.lore,
      characterId = null,
      eventId = null,
      workId = null,
      sceneId = null,
      familyTree = false,
      loreNetwork = false,
      create = false;

  const ShellTarget.event(this.worldId, int this.eventId)
    : tab = WorldTab.time,
      characterId = null,
      loreId = null,
      workId = null,
      sceneId = null,
      familyTree = false,
      loreNetwork = false,
      create = false;

  const ShellTarget.story(this.worldId, {this.workId, this.sceneId})
    : tab = WorldTab.story,
      characterId = null,
      loreId = null,
      eventId = null,
      familyTree = false,
      loreNetwork = false,
      create = false;

  const ShellTarget.newCharacter(this.worldId)
    : tab = WorldTab.people,
      characterId = null,
      loreId = null,
      eventId = null,
      workId = null,
      sceneId = null,
      familyTree = false,
      loreNetwork = false,
      create = true;

  const ShellTarget.newLore(this.worldId)
    : tab = WorldTab.lore,
      characterId = null,
      loreId = null,
      eventId = null,
      workId = null,
      sceneId = null,
      familyTree = false,
      loreNetwork = false,
      create = true;

  /// Where a result of "检查设定矛盾" can be looked at and fixed.
  factory ShellTarget.forIssue(int worldId, ConsistencyIssue issue) =>
      switch (issue.targetType) {
        'lore' => ShellTarget.lore(worldId, issue.targetId),
        'timeline' => ShellTarget.event(worldId, issue.targetId),
        'relation' => ShellTarget.tab(worldId, WorldTab.rel),
        // A missing cover belongs to the work, everything else to a scene.
        'story' when issue.ruleId == 'RULE_MEDIA_FILE_INTEGRITY' =>
          ShellTarget.story(worldId, workId: issue.targetId),
        'story' => ShellTarget.story(worldId, sceneId: issue.targetId),
        _ => ShellTarget.character(worldId, issue.targetId),
      };

  /// Route that opens this target in a shell of its own.
  String get location {
    final id = characterId;
    if (id != null) return '/world/$worldId/character/$id';
    if (create && tab == WorldTab.people) {
      return '/world/$worldId/character/new';
    }
    final path = switch (tab) {
      WorldTab.people => '/world/$worldId',
      WorldTab.rel =>
        familyTree
            ? '/world/$worldId/family-tree'
            : '/world/$worldId/relations',
      WorldTab.lore =>
        loreNetwork
            ? '/world/$worldId/knowledge-network'
            : '/world/$worldId/lore',
      WorldTab.time => '/world/$worldId/chronicle',
      WorldTab.story => '/world/$worldId/story',
    };
    final query = {
      if (loreId != null) 'loreId': '$loreId',
      if (create) 'new': '1',
      if (eventId != null) 'eventId': '$eventId',
      if (workId != null) 'workId': '$workId',
      if (sceneId != null) 'sceneId': '$sceneId',
    };
    return Uri(
      path: path,
      queryParameters: query.isEmpty ? null : query,
    ).toString();
  }
}

/// A mounted main shell.
abstract interface class ShellHost {
  /// Whether no other page or dialog covers this shell.
  bool get isFrontmost;

  /// World currently shown, `null` on the home page.
  int? get shownWorldId;

  Future<void> openTarget(ShellTarget target);

  void openSearch();
}

/// Mounted shells, bottom first. Lets app-wide shortcuts and dialogs move
/// inside the shell the user is looking at instead of stacking a second one.
class ShellHosts {
  final List<ShellHost> _hosts = [];

  void add(ShellHost host) => _hosts.add(host);
  void remove(ShellHost host) => _hosts.remove(host);

  ShellHost? get frontmost {
    for (final host in _hosts.reversed) {
      if (host.isFrontmost) return host;
    }
    return null;
  }
}

final shellHostsProvider = Provider<ShellHosts>((ref) => ShellHosts());

/// Opens [target] in the shell in front, or on a page of its own when another
/// page (settings, the graph editor, …) is in front.
Future<void> openShellTarget(
  BuildContext context,
  ProviderContainer container,
  ShellTarget target,
) async {
  final host = container.read(shellHostsProvider).frontmost;
  if (host != null) return host.openTarget(target);
  if (GoRouter.maybeOf(context) == null) return;
  await context.push(target.location);
}

/// Closes the dialog [context] belongs to, then opens [target].
Future<void> closeAndOpenShellTarget(
  BuildContext context,
  ShellTarget target,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context);
  await navigator.maybePop();
  if (!navigator.mounted) return;
  await openShellTarget(navigator.context, container, target);
}
