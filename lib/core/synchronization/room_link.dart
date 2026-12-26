import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gundiness/core/engine/score_event.dart';
import 'package:gundiness/core/networking/firebase_auth_rest.dart';
import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/rtdb_client.dart';
import 'package:gundiness/core/synchronization/room_codec.dart';
import 'package:gundiness/core/synchronization/room_link_base.dart';

export 'package:gundiness/core/synchronization/room_link_base.dart'
    show LinkState, RoomLinkBase;
import 'package:gundiness/core/synchronization/rtdb_tree.dart';
import 'package:http/http.dart' as http;

/// Live connection to one room: streams the room tree, keeps an ordered event
/// list, queues outgoing events (offline safe) and sends a presence heartbeat.
class RoomLink extends RoomLinkBase {
  RoomLink({
    required this.roomId,
    required this.rtdb,
    required this.auth,
    required this.uid,
  });

  @override
  final String roomId;
  final RtdbClient rtdb;
  final FirebaseAuthRest auth;
  @override
  final String uid;

  @override
  RoomMeta? meta;
  @override
  List<RoomMember> members = const [];

  /// All remote events in total order, `seq` = position (1..n).
  @override
  List<ScoreEvent> events = const [];
  @override
  LinkState state = LinkState.connecting;
  @override
  String? lastError;
  final PresenceTracker presence = PresenceTracker();

  /// Events the server refused (no permission / match already finished).
  @override
  final Set<String> rejectedIds = {};

  final List<ScoreEvent> _pending = [];
  RtdbTree _tree = RtdbTree();
  Object? _lastEventsMap;
  bool _hasSnapshot = false;
  bool _disposed = false;
  bool _started = false;
  bool _flushing = false;
  int _failures = 0;
  int _beat = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  http.Client? _streamClient;
  Timer? _watchdog;
  Timer? _tokenTimer;
  Timer? _beatTimer;
  Timer? _flushTimer;

  @override
  String get kind => 'internet';
  @override
  bool get hasSnapshot => _hasSnapshot;
  @override
  int get pendingCount => _pending.length;

  @override
  bool isOnline(String memberUid) =>
      memberUid == uid ? isLive : presence.isOnline(memberUid, DateTime.now());

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void start() {
    if (_started) return;
    _started = true;
    _beatTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _heartbeat(),
    );
    _flushTimer = Timer.periodic(const Duration(seconds: 5), (_) => _flush());
    _loop();
  }

  @override
  void dispose() {
    _disposed = true;
    _watchdog?.cancel();
    _tokenTimer?.cancel();
    _beatTimer?.cancel();
    _flushTimer?.cancel();
    _streamClient?.close();
    super.dispose();
  }

  void _setState(LinkState s) {
    if (state == s) return;
    state = s;
    _notify();
  }

  Future<void> _loop() async {
    var backoff = 1;
    while (!_disposed) {
      final client = http.Client();
      _streamClient = client;
      try {
        final token = (await auth.ensureSession()).idToken;
        final req = http.Request('GET', rtdb.uri('rooms/$roomId', token))
          ..headers['Accept'] = 'text/event-stream';
        final resp = await client
            .send(req)
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode == 401 || resp.statusCode == 403) {
          lastError = 'دسترسی به این اتاق وجود ندارد.';
          _setState(LinkState.denied);
          client.close();
          return;
        }
        if (resp.statusCode != 200) {
          throw RtdbException(resp.statusCode, 'stream');
        }
        _tree = RtdbTree();
        _lastEventsMap = null;
        _failures = 0;
        backoff = 1;
        _tokenTimer?.cancel();
        _tokenTimer = Timer(const Duration(minutes: 50), client.close);
        void kick() {
          _watchdog?.cancel();
          _watchdog = Timer(const Duration(seconds: 75), client.close);
        }

        kick();
        final parser = SseParser();
        await for (final line
            in resp.stream
                .transform(utf8.decoder)
                .transform(const LineSplitter())) {
          kick();
          final m = parser.feedLine(line);
          if (m == null) continue;
          final changed = _tree.applyMessage(m);
          if (changed) {
            _rebuild();
            if (state == LinkState.connected) unawaited(_flush());
          }
          if (state == LinkState.closed) break;
        }
        if (state == LinkState.closed) {
          client.close();
          return;
        }
      } on RtdbStreamClosed {
        // token revoked or permission changed: reconnect right away
      } on NetworkException {
        _failures++;
      } on AuthRestException catch (e) {
        lastError = e.message;
        _failures++;
      } on RtdbException {
        _failures++;
      } on TimeoutException {
        _failures++;
      } on IOException {
        _failures++;
      } on http.ClientException {
        _failures++;
      } catch (_) {
        _failures++;
      } finally {
        _watchdog?.cancel();
        client.close();
      }
      if (_disposed) return;
      _setState(_failures >= 3 ? LinkState.offline : LinkState.reconnecting);
      await Future<void>.delayed(Duration(seconds: backoff));
      backoff = backoff >= 20 ? 20 : backoff * 2;
    }
  }

  void _rebuild() {
    _hasSnapshot = _tree.hasSnapshot;
    if (!_hasSnapshot) return;
    final newMeta = RoomMeta.fromMap(_tree.get('meta'));
    if (newMeta == null) {
      lastError = 'اتاق بسته شده یا وجود ندارد.';
      meta = null;
      _setState(LinkState.closed);
      _notify();
      return;
    }
    meta = newMeta;
    members = parseMembers(_tree.get('members'));
    presence.observe(members, DateTime.now());
    final ev = _tree.mapAt('events');
    if (!identical(ev, _lastEventsMap)) {
      _lastEventsMap = ev;
      events = orderRemoteEvents(roomId, ev);
    }
    _failures = 0;
    state = LinkState.connected;
    _notify();
  }

  // ---------------------------------------------------------------- events

  /// Queues an event for sending (idempotent: same id is sent once).
  @override
  void pushEvent(ScoreEvent e) {
    if (_pending.any((p) => p.id == e.id) || rejectedIds.contains(e.id)) return;
    _pending.add(e);
    _notify();
    unawaited(_flush());
  }

  Future<void> _flush() async {
    if (_flushing || _disposed || _pending.isEmpty) return;
    _flushing = true;
    try {
      while (_pending.isNotEmpty && !_disposed) {
        final e = _pending.first;
        final path = 'rooms/$roomId/events/${e.id}';
        try {
          await rtdb.put(path, eventToRemote(e));
          _pending.removeAt(0);
        } on NetworkException {
          break;
        } on RtdbException catch (ex) {
          if (!ex.denied) break;
          // A retry after a lost response is also "denied" (event exists).
          Object? existing;
          try {
            existing = await rtdb.get(path);
          } catch (_) {
            break;
          }
          _pending.removeAt(0);
          if (existing == null) {
            rejectedIds.add(e.id);
            lastError =
                'ثبت یکی از امتیازها پذیرفته نشد (دسترسی یا پایان مسابقه).';
          }
        } on AuthRestException {
          break;
        }
      }
    } finally {
      _flushing = false;
      _notify();
    }
  }

  Future<void> _heartbeat() async {
    if (_disposed || state != LinkState.connected) return;
    _beat++;
    try {
      await rtdb.patch('rooms/$roomId/members/$uid', {'beat': _beat});
    } catch (_) {}
  }

  // --------------------------------------------------------------- actions

  @override
  Future<void> setSide(String memberUid, int? side) async {
    final path = 'rooms/$roomId/members/$memberUid/side';
    if (side == null) {
      await rtdb.delete(path);
    } else {
      await rtdb.put(path, side);
    }
  }

  /// Host: freeze the sides and start the match.
  @override
  Future<void> startMatch(List<RoomSideSnapshot> sides) => rtdb.patch(
    'rooms/$roomId/meta',
    {'sidesJson': encodeSides(sides), 'status': 'playing'},
  );

  /// Host: the match is over (no more events accepted).
  @override
  Future<void> markFinished() =>
      rtdb.patch('rooms/$roomId/meta', {'status': 'finished'});

  /// Host: remove the room and its join code from the server.
  @override
  Future<void> closeRoom() async {
    final code = meta?.code ?? '';
    if (code.isNotEmpty) {
      try {
        await rtdb.delete('codes/$code');
      } catch (_) {}
    }
    await rtdb.delete('rooms/$roomId');
  }

  /// Member: leave the room (the local copy of the match stays).
  @override
  Future<void> leave() => rtdb.delete('rooms/$roomId/members/$uid');
}
