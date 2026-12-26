import 'dart:async';

import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/local_protocol.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';

/// A player's connection to a local room host. Reconnects by itself after a
/// drop, keeps unsent events queued, and rebuilds its state from the host's
/// snapshot every time it (re)connects.
class LocalClientLink extends RoomLinkBase {
  LocalClientLink({
    required String kind,
    required this.uid,
    required this.name,
    required this.animal,
    required String code,
    required this.connector,
    this.maxBackoff = const Duration(seconds: 8),
    this.initialBackoff = const Duration(seconds: 1),
    this.onDispose,
  }) : _kind = kind,
       _backoff = initialBackoff,
       _code = normalizeRoomCode(code) {
    _first.future.ignore();
  }

  final String _kind;
  final String _code;
  @override
  final String uid;
  final String name;
  final String animal;
  final Future<PeerConnection> Function() connector;
  final Duration maxBackoff;
  final Duration initialBackoff;

  /// Called once when the link is disposed (e.g. to stop Nearby discovery).
  final void Function()? onDispose;

  String _roomId = '';
  RoomMeta? _meta;
  List<RoomMember> _members = const [];
  final List<ScoreEvent> _log = [];
  final Set<String> _ids = {};
  List<ScoreEvent> _eventsView = const [];
  final List<ScoreEvent> _pending = [];
  final Set<String> _sent = {};
  PeerConnection? _conn;
  bool _ready = false;
  bool _disposed = false;
  int _fails = 0;
  Duration _backoff;
  Timer? _beat;
  final Completer<void> _first = Completer<void>();

  @override
  LinkState state = LinkState.connecting;
  @override
  String? lastError;
  @override
  final Set<String> rejectedIds = {};

  @override
  String get kind => _kind;
  @override
  String get roomId => _roomId;
  @override
  RoomMeta? get meta => _meta;
  @override
  List<RoomMember> get members => _members;
  @override
  List<ScoreEvent> get events => _eventsView;
  @override
  int get pendingCount => _pending.length;
  @override
  bool get hasSnapshot => _ready || _meta != null && _log.isNotEmpty;
  @override
  bool isOnline(String memberUid) {
    if (memberUid == uid) return _ready;
    for (final m in _members) {
      if (m.uid == memberUid) return m.online ?? false;
    }
    return false;
  }

  /// Completes after the first full snapshot; fails if the host refuses us.
  Future<void> get firstReady => _first.future;

  void start() {
    _beat = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_ready) _conn?.send({'t': 'beat'});
    });
    _loop();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _loop() async {
    while (!_disposed) {
      final done = Completer<void>();
      try {
        final c = await connector().timeout(const Duration(seconds: 15));
        if (_disposed) {
          c.close();
          return;
        }
        _conn = c;
        _ready = false;
        _sent.clear();
        c.messages.listen(
          _onMessage,
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          onError: (Object _) {
            if (!done.isCompleted) done.complete();
          },
        );
        c.send({
          't': 'hello',
          'v': kProtoVersion,
          'uid': uid,
          'name': name,
          'animal': animal,
          'code': _code,
        });
        await done.future;
      } catch (_) {
        // unreachable host: fall through to the retry delay
      }
      _ready = false;
      _conn = null;
      if (_disposed || state == LinkState.closed || state == LinkState.denied)
        return;
      _fails++;
      state = _fails >= 3 ? LinkState.offline : LinkState.reconnecting;
      _notify();
      await Future<void>.delayed(_backoff);
      _backoff = _backoff * 2 > maxBackoff ? maxBackoff : _backoff * 2;
    }
  }

  void _onMessage(Map<String, dynamic> m) {
    switch (m['t']) {
      case 'welcome':
        final meta = RoomMeta.fromMap(m['meta']);
        if (meta == null) return;
        _meta = meta;
        _roomId = meta.roomId;
        _members = _parseMembers(m['members']);
        _log.clear();
        _ids.clear();
        _eventsView = const [];
      case 'evs':
        final list = m['list'];
        if (list is List) {
          for (final raw in list) {
            _accept(eventFromWire(_roomId, raw));
          }
        }
      case 'ready':
        _ready = true;
        _fails = 0;
        _backoff = initialBackoff;
        state = LinkState.connected;
        _eventsView = List.unmodifiable(_log);
        if (!_first.isCompleted) _first.complete();
        _flush();
        _notify();
      case 'ev':
        if (_accept(eventFromWire(_roomId, m['e']))) {
          _eventsView = List.unmodifiable(_log);
        }
        _notify();
      case 'rej':
        final id = m['id'];
        if (id is String) {
          _pending.removeWhere((e) => e.id == id);
          rejectedIds.add(id);
          lastError =
              'ثبت یکی از امتیازها پذیرفته نشد (دسترسی یا پایان مسابقه).';
          _notify();
        }
      case 'members':
        _members = _parseMembers(m['list']);
        _notify();
      case 'meta':
        final meta = RoomMeta.fromMap(m['meta']);
        if (meta != null) {
          _meta = meta;
          _notify();
        }
      case 'deny':
        final msg = switch (m['why']) {
          'code' => 'کد اتاق اشتباه است.',
          'finished' => 'این مسابقه تمام شده است.',
          'version' => 'نسخه برنامه با میزبان سازگار نیست.',
          _ => 'میزبان ورود شما را نپذیرفت.',
        };
        lastError = msg;
        state = LinkState.denied;
        if (!_first.isCompleted) _first.completeError(RoomException(msg));
        _conn?.close();
        _notify();
      case 'closed':
        lastError = 'میزبان اتاق را بست.';
        state = LinkState.closed;
        if (!_first.isCompleted)
          _first.completeError(RoomException(lastError!));
        _conn?.close();
        _notify();
    }
  }

  List<RoomMember> _parseMembers(Object? raw) => raw is List
      ? [
          for (final x in raw)
            if (RoomMember.fromMap(x) case final RoomMember mem) mem,
        ]
      : _members;

  /// Adds an event once; also settles the matching queued event.
  bool _accept(ScoreEvent? e) {
    if (e == null) return false;
    _pending.removeWhere((p) => p.id == e.id);
    if (!_ids.add(e.id)) return false;
    _log.add(e);
    return true;
  }

  void _flush() {
    final c = _conn;
    if (!_ready || c == null) return;
    for (final e in _pending) {
      if (_sent.add(e.id)) c.send({'t': 'ev', 'e': eventToWire(e)});
    }
  }

  @override
  void pushEvent(ScoreEvent e) {
    if (_ids.contains(e.id) ||
        rejectedIds.contains(e.id) ||
        _pending.any((p) => p.id == e.id)) {
      return;
    }
    _pending.add(e);
    _notify();
    _flush();
  }

  @override
  Future<void> setSide(String memberUid, int? side) async {
    if (memberUid != uid) return;
    _conn?.send({'t': 'side', 'side': side});
  }

  @override
  Future<void> startMatch(List<RoomSideSnapshot> sides) async =>
      throw StateError('only the host can start the match');
  @override
  Future<void> markFinished() async {}
  @override
  Future<void> closeRoom() async {}

  @override
  Future<void> leave() async {
    _conn?.send({'t': 'leave'});
    dispose();
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _beat?.cancel();
    _conn?.close();
    onDispose?.call();
    super.dispose();
  }
}
