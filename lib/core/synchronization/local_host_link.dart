import 'dart:async';

import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:gundiness/core/synchronization/local_protocol.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';

String _clip(Object? v, int max) {
  final s = v is String ? v : '';
  return s.length <= max ? s : s.substring(0, max);
}

/// The host of a local room (LAN or Nearby). The host phone is the single
/// authority: it orders every event, enforces who may write what, and keeps
/// the member list. Other phones connect to it through a [HostTransport].
class LocalHostLink extends RoomLinkBase {
  LocalHostLink({
    required String kind,
    required this.roomId,
    required this.uid,
    required this.transport,
    required this.advert,
    required RoomMeta meta,
    required RoomMember self,
    List<ScoreEvent> initialEvents = const [],
    List<RoomMember> knownMembers = const [],
    this.peerTimeout = const Duration(seconds: 35),
  }) : _kind = kind,
       _meta = meta {
    _members[uid] = self.copyWith(online: true);
    for (final m in knownMembers) {
      if (m.uid != uid) _members[m.uid] = m.copyWith(online: false);
    }
    for (final e in initialEvents) {
      final s = e.copyWith(seq: _log.length + 1);
      _log.add(s);
      _byId[s.id] = s;
    }
    _publish(events: true);
  }

  final String _kind;
  @override
  final String roomId;
  @override
  final String uid;
  final HostTransport transport;
  final HostAdvert advert;
  final Duration peerTimeout;

  RoomMeta _meta;
  final Map<String, RoomMember> _members = {};
  final Map<String, PeerConnection> _conns = {};
  final Map<String, DateTime> _seen = {};
  final List<ScoreEvent> _log = [];
  final Map<String, ScoreEvent> _byId = {};
  List<ScoreEvent> _eventsView = const [];
  List<RoomMember> _membersView = const [];
  StreamSubscription<PeerConnection>? _sub;
  Timer? _sweep;
  Timer? _autoClose;
  bool _disposed = false;

  @override
  LinkState state = LinkState.connecting;
  @override
  String? lastError;
  @override
  final Set<String> rejectedIds = {};

  @override
  String get kind => _kind;
  @override
  RoomMeta get meta => _meta;
  @override
  List<RoomMember> get members => _membersView;
  @override
  List<ScoreEvent> get events => _eventsView;
  @override
  int get pendingCount => 0;
  @override
  bool get hasSnapshot => true;
  @override
  List<String> get addressHints => transport.addresses;
  @override
  bool isOnline(String memberUid) =>
      memberUid == uid || (_members[memberUid]?.online ?? false);

  Future<void> start() async {
    await transport.start(advert);
    _sub = transport.incoming.listen(_onPeer);
    _sweep = Timer.periodic(const Duration(seconds: 10), (_) => _sweepDead());
    state = LinkState.connected;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _publish({bool events = false}) {
    _membersView = List.unmodifiable(_members.values);
    if (events) _eventsView = List.unmodifiable(_log);
    _notify();
  }

  void _broadcast(Map<String, dynamic> msg) {
    for (final c in _conns.values) {
      c.send(msg);
    }
  }

  void _broadcastMembers() => _broadcast({
    't': 'members',
    'list': [for (final m in _members.values) m.toMap()],
  });

  // ------------------------------------------------------------ connections

  void _onPeer(PeerConnection c) {
    String? who;
    var wrong = 0;
    final handshake = Timer(const Duration(seconds: 10), () {
      if (who == null) c.close();
    });
    c.messages.listen(
      (m) {
        final t = m['t'];
        final u = who;
        if (u == null) {
          if (t != 'hello') return;
          final res = _handshake(c, m);
          if (res == null) {
            if (++wrong >= 5) c.close();
            return;
          }
          who = res;
          handshake.cancel();
          return;
        }
        _seen[u] = DateTime.now();
        switch (t) {
          case 'ev':
            _onClientEvent(u, m['e']);
          case 'side':
            if (_meta.isLobby) {
              final s = m['side'];
              _setSide(
                u,
                (s is int && s >= 0 && s < _meta.sideCount) ? s : null,
              );
            }
          case 'leave':
            _members.remove(u);
            _conns.remove(u)?.close();
            _seen.remove(u);
            _broadcastMembers();
            _publish();
        }
      },
      onDone: () {
        handshake.cancel();
        final u = who;
        if (u != null) _gone(u, c);
      },
      onError: (Object _) {},
    );
  }

  String? _handshake(PeerConnection c, Map<String, dynamic> m) {
    final u = m['uid'];
    if (m['v'] != kProtoVersion) {
      c.send({'t': 'deny', 'why': 'version'});
      return null;
    }
    if (u is! String || u.isEmpty || u.length > 64 || u == uid) {
      c.send({'t': 'deny', 'why': 'bad'});
      return null;
    }
    if (normalizeRoomCode((m['code'] as String?) ?? '') != _meta.code) {
      c.send({'t': 'deny', 'why': 'code'});
      return null;
    }
    if (_meta.isFinished && !_members.containsKey(u)) {
      c.send({'t': 'deny', 'why': 'finished'});
      return null;
    }
    final old = _conns[u];
    if (old != null && !identical(old, c)) old.close();
    final prev = _members[u];
    _members[u] = RoomMember(
      uid: u,
      name: _clip(m['name'], 60),
      animal: _clip(m['animal'], 20),
      beat: 0,
      side: prev?.side,
      online: true,
    );
    _conns[u] = c;
    _seen[u] = DateTime.now();
    c.send({
      't': 'welcome',
      'v': kProtoVersion,
      'meta': _meta.toMap(),
      'members': [for (final x in _members.values) x.toMap()],
    });
    for (var i = 0; i < _log.length; i += kBatch) {
      c.send({
        't': 'evs',
        'list': [for (final e in _log.skip(i).take(kBatch)) eventToWire(e)],
      });
    }
    c.send({'t': 'ready'});
    _broadcastMembers();
    _publish();
    return u;
  }

  void _gone(String u, PeerConnection c) {
    if (!identical(_conns[u], c)) return;
    _conns.remove(u);
    _seen.remove(u);
    final m = _members[u];
    if (m != null) _members[u] = m.copyWith(online: false);
    _broadcastMembers();
    _publish();
  }

  void _sweepDead() {
    final now = DateTime.now();
    for (final e in List.of(_seen.entries)) {
      if (now.difference(e.value) > peerTimeout) _conns[e.key]?.close();
    }
  }

  // ----------------------------------------------------------------- events

  void _onClientEvent(String u, Object? raw) {
    final e = eventFromWire(roomId, raw);
    final c = _conns[u];
    if (e == null) return;
    final known = _byId[e.id];
    if (known != null) {
      c?.send({'t': 'ev', 'e': eventToWire(known)}); // lost echo: confirm again
      return;
    }
    final why = e.delta.abs() > 1000
        ? 'forbidden'
        : authorizeEvent(
            isHost: false,
            uid: u,
            memberSide: _members[u]?.side,
            playing: _meta.isPlaying,
            e: e,
            targetActor: _byId[e.targetEventId]?.actorId,
          );
    if (why != null) {
      c?.send({'t': 'rej', 'id': e.id, 'why': why});
      return;
    }
    _append(e);
  }

  void _append(ScoreEvent e) {
    final s = e.copyWith(
      seq: _log.length + 1,
      ts: DateTime.now().millisecondsSinceEpoch,
    );
    _log.add(s);
    _byId[s.id] = s;
    _broadcast({'t': 'ev', 'e': eventToWire(s)});
    _publish(events: true);
  }

  @override
  void pushEvent(ScoreEvent e) {
    if (_byId.containsKey(e.id) || rejectedIds.contains(e.id)) return;
    final why = authorizeEvent(
      isHost: true,
      uid: uid,
      memberSide: _members[uid]?.side,
      playing: _meta.isPlaying,
      e: e,
      targetActor: _byId[e.targetEventId]?.actorId,
    );
    if (why != null) {
      rejectedIds.add(e.id);
      lastError = 'ثبت یکی از امتیازها پذیرفته نشد (دسترسی یا پایان مسابقه).';
      _notify();
      return;
    }
    _append(e);
  }

  // ---------------------------------------------------------------- actions

  void _setSide(String u, int? side) {
    final m = _members[u];
    if (m == null) return;
    _members[u] = side == null
        ? m.copyWith(clearSide: true)
        : m.copyWith(side: side);
    _broadcastMembers();
    _publish();
  }

  @override
  Future<void> setSide(String memberUid, int? side) async =>
      _setSide(memberUid, side);

  @override
  Future<void> startMatch(List<RoomSideSnapshot> sides) async {
    _meta = _meta.copyWith(status: 'playing', sides: sides);
    _broadcast({'t': 'meta', 'meta': _meta.toMap()});
    _publish();
  }

  @override
  Future<void> markFinished() async {
    _meta = _meta.copyWith(status: 'finished');
    _broadcast({'t': 'meta', 'meta': _meta.toMap()});
    _publish();
    _autoClose ??= Timer(const Duration(seconds: 30), closeRoom);
  }

  @override
  Future<void> closeRoom() async {
    if (state == LinkState.closed) return;
    _broadcast({'t': 'closed'});
    state = LinkState.closed;
    lastError = 'اتاق بسته شد.';
    _notify();
    // give the "closed" message time to leave before the sockets are cut
    await Future<void>.delayed(const Duration(milliseconds: 200));
    _teardown();
  }

  @override
  Future<void> leave() => closeRoom();

  bool _torn = false;

  void _teardown() {
    if (_torn) return;
    _torn = true;
    _sweep?.cancel();
    _autoClose?.cancel();
    _sub?.cancel();
    for (final c in List.of(_conns.values)) {
      c.close();
    }
    _conns.clear();
    transport.stop();
  }

  @override
  void dispose() {
    _disposed = true;
    _teardown();
    super.dispose();
  }
}
