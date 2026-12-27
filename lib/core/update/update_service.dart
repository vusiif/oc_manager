import 'update_config.dart';
import 'update_fetcher.dart';
import 'update_manifest.dart';
import 'update_state.dart';

sealed class UpdateCheckResult {
  const UpdateCheckResult();
}

class UpdateAvailable extends UpdateCheckResult {
  final UpdateManifest manifest;
  final UpdateDownload download;

  /// Whether the official server knows this version. If it is down or still
  /// serves an older file, GitHub is offered first.
  final bool officialReachable;

  const UpdateAvailable({
    required this.manifest,
    required this.download,
    required this.officialReachable,
  });
}

class UpToDate extends UpdateCheckResult {
  const UpToDate();
}

class UpdateCheckFailed extends UpdateCheckResult {
  final UpdateException official;
  final UpdateException github;
  const UpdateCheckFailed({required this.official, required this.github});
}

/// Looks for a newer version on the official server and on GitHub. Both serve
/// the same signed file, so neither has to be trusted.
class UpdateService {
  final UpdateStateStore store;
  final UpdateFetcher fetch;
  final List<String> publicKeys;
  final AppVersion currentVersion;
  final UpdatePlatform? platform;
  final DateTime Function() now;

  UpdateService({
    required this.store,
    required this.currentVersion,
    required this.platform,
    this.fetch = fetchUpdateInfo,
    this.publicKeys = kUpdatePublicKeys,
    this.now = DateTime.now,
  });

  /// How long GitHub may go unasked. Without this, whoever takes over an
  /// expired official domain could hide new versions by replaying an old file.
  static const githubInterval = Duration(days: 30);

  Future<UpdateState>? _loading;
  UpdateState? _state;
  Future<void> _saving = Future.value();

  bool get isConfigured => publicKeys.isNotEmpty && platform != null;

  Future<UpdateState> state() async {
    if (_state case final current?) return current;
    final loaded = await (_loading ??= store.load());
    // Another caller may have loaded and changed it in the meantime.
    return _state ??= loaded;
  }

  Future<UpdateState> _update(UpdateState Function(UpdateState) change) async {
    await state();
    final next = _state = change(_state!);
    // Saves run in order; a failed one must not block those after it.
    final save = _saving.then((_) => store.save(next));
    _saving = save.catchError((_) {});
    await save;
    return next;
  }

  /// Records the user's choice, which also answers the first-run notice.
  Future<UpdateState> setAutoCheck(bool enabled) =>
      _update((s) => s.copyWith(noticeShown: true, autoCheck: enabled));

  Future<bool> isAutoCheckDue() async {
    final s = await state();
    if (!isConfigured || !s.noticeShown || !s.autoCheck) return false;
    final last = s.lastAutoCheck;
    if (last == null) return true;
    final today = now();
    return last.year != today.year ||
        last.month != today.month ||
        last.day != today.day;
  }

  /// Returns `null` when no automatic check is due.
  Future<UpdateCheckResult?> checkAutomatically() async {
    if (!await isAutoCheckDue()) return null;
    // Saved first: if this fails, the daily limit could not be kept.
    final s = await _update((s) => s.copyWith(lastAutoCheck: now()));
    final lastGithub = s.lastGithubSuccess;
    final githubDue =
        lastGithub == null ||
        now().difference(lastGithub).abs() >= githubInterval;
    return _check(askGithubAnyway: githubDue);
  }

  Future<UpdateCheckResult> checkNow() => _check(askGithubAnyway: true);

  Future<UpdateCheckResult> _check({required bool askGithubAnyway}) async {
    if (!isConfigured) throw StateError('update check is not configured');
    final s = await state();
    final officialUri = officialUpdateInfoUri(
      s.officialHost ?? kDefaultUpdateHost,
    );

    final Object official;
    final Object? github;
    if (askGithubAnyway) {
      (official, github) = await (
        _query(officialUri, s.highestSequence),
        _query(kGithubUpdateInfoUri, s.highestSequence),
      ).wait;
    } else {
      official = await _query(officialUri, s.highestSequence);
      github = official is UpdateException
          ? await _query(kGithubUpdateInfoUri, s.highestSequence)
          : null;
    }

    final found = [
      official,
      github,
    ].whereType<UpdateManifest>().toList(growable: false);
    if (found.isEmpty) {
      return UpdateCheckFailed(
        official: official as UpdateException,
        github: github! as UpdateException,
      );
    }
    final newest = found.reduce((a, b) => b.sequence > a.sequence ? b : a);

    try {
      await _update((s) {
        final isNewer = newest.sequence >= s.highestSequence;
        return s.copyWith(
          officialHost: isNewer ? newest.officialHost : null,
          highestSequence: isNewer ? newest.sequence : null,
          lastGithubSuccess: github is UpdateManifest ? now() : null,
        );
      });
    } catch (_) {
      // The answer is still valid even if it could not be remembered.
    }

    final download = newest.downloads[platform];
    if (download == null || newest.version.compareTo(currentVersion) <= 0) {
      return const UpToDate();
    }
    return UpdateAvailable(
      manifest: newest,
      download: download,
      officialReachable:
          official is UpdateManifest && official.sequence == newest.sequence,
    );
  }

  /// Returns an [UpdateManifest] or an [UpdateException].
  Future<Object> _query(Uri uri, int highestSequence) async {
    try {
      final manifest = await SignedUpdateFile.open(
        await fetch(uri),
        publicKeys: publicKeys,
      );
      if (manifest.sequence < highestSequence) {
        return const UpdateException(UpdateFailure.stale);
      }
      return manifest;
    } on UpdateException catch (e) {
      return e;
    } catch (_) {
      return const UpdateException(UpdateFailure.network);
    }
  }
}
