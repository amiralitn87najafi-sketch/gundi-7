import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:gundiness/core/engine/pingpong.dart';
import 'package:gundiness/core/engine/rounds.dart';
import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/synchronization/event_merge.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';
import 'package:gundiness/shared/models/models.dart';
import 'package:gundiness/shared/services/repositories.dart';
import 'package:uuid/uuid.dart';

/// Live state of one match on this device.
///
/// Local match: UI updates instantly (in-memory replay); writes are queued and
/// persisted in order. Online match ([link] != null): events are sent through
/// the room link, remote events are merged in, and the ordered list is
/// mirrored into the local database (offline history).
abstract class MatchSessionBase<S> extends ChangeNotifier {
  MatchSessionBase({
    required this.repo,
    required this.match,
    required List<ScoreEvent> events,
    this.actorId,
    this.onStatusChanged,
    this.link,
  }) : _events = [...events];

  final MatchRepository repo;
  final MatchRecord match;
  final String? actorId;
  final RoomLinkBase? link;

  /// Called (outside build) after the match finished, was reopened, or its
  /// live summary changed.
  final VoidCallback? onStatusChanged;

  static const _uuid = Uuid();
  final List<ScoreEvent> _events;
  late S state;
  late bool _persistedFinished;
  Future<void> _tail = Future<void>.value();
  bool _disposed = false;
  Object? error;

  // online merge bookkeeping
  Object? _lastRemote;
  bool _hasLocalOnly = false;
  bool _resent = false;
  Timer? _mirrorTimer;

  S computeState(List<ScoreEvent> events);
  bool stateFinished(S s);
  int? stateWinner(S s);
  Map<String, dynamic> stateSummary(S s);

  /// Persist the summary after every action (cheap for round-based games).
  bool get liveSummary => false;

  /// Subclasses call this at the end of their constructor.
  void init() {
    state = computeState(_events);
    _persistedFinished = match.finished;
    final l = link;
    if (l != null) {
      l.addListener(_onLink);
      _onLink();
    }
  }

  List<ScoreEvent> get events => List.unmodifiable(_events);
  int get nextSeq => _events.isEmpty ? 1 : _events.last.seq + 1;
  bool get canUndo => EventLog.activeActions(_events).isNotEmpty;
  bool get finished => stateFinished(state);
  bool get online => link != null;

  // ---------------------------------------------------------- permissions

  bool get isHost => link == null || link!.isHost;
  int? get mySide => link?.mySide;

  /// Players score only for their own side; the host may score for anyone.
  bool canScoreSide(int side) => link == null || isHost || mySide == side;

  /// Free-points rounds and manual finish are host-only in online matches.
  bool get canEnterFree => isHost;

  /// Host can undo anything; others only their own last action.
  bool get canUndoNow {
    if (!canUndo) return false;
    if (isHost) return true;
    final a = EventLog.activeActions(_events);
    return a.isNotEmpty && a.last.actorId == link!.uid;
  }

  // ---------------------------------------------------------------- events

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  ScoreEvent makeEvent(
    ScoreEventType type, {
    int? side,
    int delta = 0,
    String? targetEventId,
    Map<String, dynamic>? payload,
  }) => ScoreEvent(
    id: _uuid.v4(),
    matchId: match.id,
    seq: nextSeq,
    ts: DateTime.now().millisecondsSinceEpoch,
    actorId: actorId,
    type: type,
    side: side,
    delta: delta,
    targetEventId: targetEventId,
    payload: payload,
  );

  /// Cancels the latest action by appending an undo event (nothing is deleted).
  void undo() {
    if (!canUndoNow) return;
    final active = EventLog.activeActions(_events);
    apply(makeEvent(ScoreEventType.undo, targetEventId: active.last.id));
  }

  void apply(ScoreEvent e) {
    _events.add(e);
    state = computeState(_events);
    _notify();
    final l = link;
    if (l != null) {
      _hasLocalOnly = true;
      l.pushEvent(e);
      _scheduleMirror();
      return;
    }
    _tail = _tail
        .then((_) async {
          await repo.insertEvent(e);
          await _syncStatus();
        })
        .catchError((Object err) {
          error = err;
          _notify();
        });
  }

  /// Merges the room's ordered remote events with events not yet echoed back.
  void _onLink() {
    final l = link;
    if (l == null) return;
    if (l.hasSnapshot && (!identical(l.events, _lastRemote) || _hasLocalOnly)) {
      _lastRemote = l.events;
      final merged = mergeEvents(
        local: _events,
        remote: l.events,
        rejected: l.rejectedIds,
      );
      final localOnly = merged.localOnly;
      _events
        ..clear()
        ..addAll(merged.events);
      _hasLocalOnly = localOnly.isNotEmpty;
      state = computeState(_events);
      _scheduleMirror();
      if (!_resent) {
        // events saved locally while offline but never sent
        _resent = true;
        for (final e in localOnly) {
          l.pushEvent(e);
        }
      }
    }
    _notify();
  }

  void _scheduleMirror() {
    if (link == null || _disposed) return;
    _mirrorTimer ??= Timer(const Duration(milliseconds: 800), _runMirror);
  }

  void _runMirror() {
    _mirrorTimer?.cancel();
    _mirrorTimer = null;
    final snapshot = List<ScoreEvent>.of(_events);
    _tail = _tail
        .then((_) async {
          await repo.replaceEvents(match.id, snapshot);
          await _syncStatus();
        })
        .catchError((Object err) {
          error = err;
          _notify();
        });
  }

  Future<void> _syncStatus() async {
    final finishedNow = stateFinished(state);
    var changed = false;
    if (finishedNow && !_persistedFinished) {
      await repo.finishMatch(
        match.id,
        stateWinner(state)!,
        stateSummary(state),
      );
      _persistedFinished = true;
      changed = true;
    } else if (!finishedNow && _persistedFinished) {
      await repo.reopenMatch(match.id);
      _persistedFinished = false;
      changed = true;
    }
    if (liveSummary && !finishedNow) {
      await repo.updateSummary(match.id, stateSummary(state));
      changed = true;
    }
    if (changed) onStatusChanged?.call();
  }

  /// Completes when every queued write has reached the database.
  Future<void> flush() {
    if (_mirrorTimer != null) _runMirror();
    return _tail;
  }

  @override
  void dispose() {
    if (_mirrorTimer != null) _runMirror();
    link?.removeListener(_onLink);
    _disposed = true;
    super.dispose();
  }
}

class PingPongSession extends MatchSessionBase<PingPongState> {
  PingPongSession({
    required MatchRepository repo,
    required MatchRecord match,
    required List<ScoreEvent> events,
    String? actorId,
    VoidCallback? onStatusChanged,
    RoomLinkBase? link,
  }) : config = match.pingPongConfig,
       super(
         repo: repo,
         match: match,
         events: events,
         actorId: actorId,
         onStatusChanged: onStatusChanged,
         link: link,
       ) {
    init();
  }

  final PingPongConfig config;

  @override
  PingPongState computeState(List<ScoreEvent> events) =>
      PingPongEngine.replay(config, events);
  @override
  bool stateFinished(PingPongState s) => s.finished;
  @override
  int? stateWinner(PingPongState s) => s.winner;
  @override
  Map<String, dynamic> stateSummary(PingPongState s) => {
    'sets': s.finishedSets,
    'setsWon': s.setsWon,
  };

  bool canDecrement(int side) => PingPongEngine.canDecrement(state, side);

  void addPoint(int side, int delta) {
    if (state.finished || !canScoreSide(side)) return;
    if (delta < 0 && !canDecrement(side)) return;
    apply(makeEvent(ScoreEventType.point, side: side, delta: delta));
  }
}

class RoundsSession extends MatchSessionBase<RoundsState> {
  RoundsSession({
    required MatchRepository repo,
    required MatchRecord match,
    required List<ScoreEvent> events,
    String? actorId,
    VoidCallback? onStatusChanged,
    RoomLinkBase? link,
  }) : config = match.roundsConfig,
       super(
         repo: repo,
         match: match,
         events: events,
         actorId: actorId,
         onStatusChanged: onStatusChanged,
         link: link,
       ) {
    init();
  }

  final RoundsConfig config;

  @override
  RoundsState computeState(List<ScoreEvent> events) =>
      RoundsEngine.replay(config, events);
  @override
  bool stateFinished(RoundsState s) => s.finished;
  @override
  int? stateWinner(RoundsState s) => s.winner;
  @override
  Map<String, dynamic> stateSummary(RoundsState s) => {
    'totals': s.totals,
    'rounds': s.roundsPlayed,
  };
  @override
  bool get liveSummary => true;

  bool get canFinishManually =>
      isHost && RoundsEngine.canFinishManually(config, state);

  /// Records one round: a delta for every side. [side] = the scoring side for
  /// "winner + type" rounds (lets the server check who may write it).
  void addRound(List<int> deltas, {String label = '', int? side}) {
    if (state.finished || deltas.length != config.sideCount) return;
    if (side != null && !canScoreSide(side)) return;
    if (side == null && !canEnterFree) return;
    apply(
      makeEvent(
        ScoreEventType.round,
        side: side,
        payload: {'deltas': deltas, 'label': label},
      ),
    );
  }

  void finishManually() {
    if (!canFinishManually) return;
    apply(makeEvent(ScoreEventType.finish));
  }
}
