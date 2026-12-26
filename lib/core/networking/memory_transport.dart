import 'dart:async';
import 'dart:convert';

import 'package:gundiness/core/networking/peer.dart';

/// In-memory network used by the tests: messages are JSON round-tripped (so
/// anything non-serializable fails), delivered asynchronously, and the whole
/// network can be cut to simulate outages.
class MemoryPeer implements PeerConnection {
  MemoryPeer._(this.id);

  @override
  final String id;
  MemoryPeer? _other;
  final StreamController<Map<String, dynamic>> _ctrl =
      StreamController<Map<String, dynamic>>();
  bool _closed = false;

  static List<MemoryPeer> pair(String a, String b) {
    final x = MemoryPeer._(a);
    final y = MemoryPeer._(b);
    x._other = y;
    y._other = x;
    return [x, y];
  }

  @override
  Stream<Map<String, dynamic>> get messages => _ctrl.stream;
  @override
  bool get isClosed => _closed;

  @override
  void send(Map<String, dynamic> message) {
    final o = _other;
    if (_closed || o == null || o._closed) return;
    final copy = jsonDecode(jsonEncode(message)) as Map<String, dynamic>;
    scheduleMicrotask(() {
      if (!o._closed) o._ctrl.add(copy);
    });
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    // let messages that were already sent reach the other side, like a real
    // socket does, then end both streams
    await Future<void>(() {});
    await _ctrl.close();
    final o = _other;
    if (o != null && !o._closed) {
      o._closed = true;
      await o._ctrl.close();
    }
  }
}

class MemoryNetwork {
  final StreamController<PeerConnection> _incoming =
      StreamController<PeerConnection>.broadcast();
  final List<MemoryPeer> _clientEnds = [];
  bool hostUp = false;

  /// When true, new connections fail (like being out of range).
  bool blocked = false;
  int _n = 0;
  HostAdvert? advert;

  HostTransport hostTransport() => _MemHost(this);
  ClientTransport clientTransport() => _MemClient(this);

  /// Simulates a network outage: every open connection drops.
  void dropAll() {
    for (final c in List.of(_clientEnds)) {
      c.close();
    }
    _clientEnds.clear();
  }
}

class _MemHost implements HostTransport {
  _MemHost(this.net);
  final MemoryNetwork net;
  @override
  Stream<PeerConnection> get incoming => net._incoming.stream;
  @override
  List<String> get addresses => const ['memory:0'];
  @override
  Future<void> start(HostAdvert advert) async {
    net.hostUp = true;
    net.advert = advert;
  }

  @override
  Future<void> stop() async {
    net.hostUp = false;
    net.dropAll();
  }
}

class _MemClient implements ClientTransport {
  _MemClient(this.net);
  final MemoryNetwork net;
  @override
  Stream<List<DiscoveredHost>> discover() => Stream.value([
    if (net.hostUp && net.advert != null)
      DiscoveredHost(
        id: 'mem',
        name: net.advert!.hostName,
        title: net.advert!.title,
        gameType: net.advert!.gameType,
        method: 'lan',
      ),
  ]);
  @override
  Future<void> stopDiscovery() async {}
  @override
  Future<PeerConnection> connect(DiscoveredHost host) async {
    if (!net.hostUp || net.blocked) throw StateError('unreachable');
    final p = MemoryPeer.pair('h${net._n}', 'c${net._n++}');
    net._clientEnds.add(p[1]);
    net._incoming.add(p[0]);
    return p[1];
  }
}
