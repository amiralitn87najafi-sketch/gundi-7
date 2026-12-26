import 'package:gundiness/core/engine/score_event.dart';

class MergeResult {
  const MergeResult(this.events, this.localOnly);

  /// Remote events (already in the room's order) followed by this phone's
  /// events the room has not echoed back yet, numbered on.
  final List<ScoreEvent> events;
  final List<ScoreEvent> localOnly;
}

/// Combines the room's ordered events with events created here but not
/// confirmed yet. Events the room refused are dropped.
MergeResult mergeEvents({
  required List<ScoreEvent> local,
  required List<ScoreEvent> remote,
  required Set<String> rejected,
}) {
  final remoteIds = {for (final e in remote) e.id};
  final localOnly = [
    for (final e in local)
      if (!remoteIds.contains(e.id) && !rejected.contains(e.id)) e,
  ];
  var seq = remote.isEmpty ? 0 : remote.last.seq;
  return MergeResult([
    ...remote,
    for (final e in localOnly) e.copyWith(seq: ++seq),
  ], localOnly);
}
