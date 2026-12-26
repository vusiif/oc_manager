import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'update_manifest.dart';

/// What the update check remembers between runs.
class UpdateState {
  /// Nothing is checked automatically before the user has seen the notice.
  final bool noticeShown;
  final bool autoCheck;

  /// Official host named by the newest signed file seen so far.
  final String? officialHost;
  final int highestSequence;
  final DateTime? lastAutoCheck;
  final DateTime? lastGithubSuccess;

  const UpdateState({
    this.noticeShown = false,
    this.autoCheck = true,
    this.officialHost,
    this.highestSequence = 0,
    this.lastAutoCheck,
    this.lastGithubSuccess,
  });

  UpdateState copyWith({
    bool? noticeShown,
    bool? autoCheck,
    String? officialHost,
    int? highestSequence,
    DateTime? lastAutoCheck,
    DateTime? lastGithubSuccess,
  }) => UpdateState(
    noticeShown: noticeShown ?? this.noticeShown,
    autoCheck: autoCheck ?? this.autoCheck,
    officialHost: officialHost ?? this.officialHost,
    highestSequence: highestSequence ?? this.highestSequence,
    lastAutoCheck: lastAutoCheck ?? this.lastAutoCheck,
    lastGithubSuccess: lastGithubSuccess ?? this.lastGithubSuccess,
  );

  Map<String, dynamic> toJson() => {
    'noticeShown': noticeShown,
    'autoCheck': autoCheck,
    'officialHost': officialHost,
    'highestSequence': highestSequence,
    'lastAutoCheck': lastAutoCheck?.toIso8601String(),
    'lastGithubSuccess': lastGithubSuccess?.toIso8601String(),
  };

  factory UpdateState.fromJson(Map<String, dynamic> json) {
    final host = json['officialHost'];
    return UpdateState(
      noticeShown: json['noticeShown'] as bool,
      autoCheck: json['autoCheck'] as bool,
      officialHost: host is String && UpdateManifest.isValidHost(host)
          ? host
          : null,
      highestSequence: json['highestSequence'] as int,
      lastAutoCheck: DateTime.tryParse('${json['lastAutoCheck']}'),
      lastGithubSuccess: DateTime.tryParse('${json['lastGithubSuccess']}'),
    );
  }
}

abstract interface class UpdateStateStore {
  Future<UpdateState> load();
  Future<void> save(UpdateState state);
}

/// Keeps the state in a file of its own rather than in the database, so that
/// restoring a backup does not undo the user's choice about going online.
class FileUpdateStateStore implements UpdateStateStore {
  final Future<Directory> Function() directory;
  const FileUpdateStateStore(this.directory);

  Future<File> _file() async =>
      File(p.join((await directory()).path, 'update_state.json'));

  @override
  Future<UpdateState> load() async {
    try {
      final text = await (await _file()).readAsString();
      return UpdateState.fromJson(jsonDecode(text) as Map<String, dynamic>);
    } catch (_) {
      // Missing or damaged: start over, which asks the user again.
      return const UpdateState();
    }
  }

  @override
  Future<void> save(UpdateState state) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(state.toJson()), flush: true);
    await temp.rename(file.path);
  }
}
