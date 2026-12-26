import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:gundiness/core/networking/peer.dart';

const int kLanPort = 45679;
const int kLanBeaconPort = 45678;

/// A WebSocket as a [PeerConnection]. Dead peers are detected by pings.
class WsPeer implements PeerConnection {
  WsPeer(this._ws, this.id) {
    _ws.pingInterval = const Duration(seconds: 10);
    _ws.listen(
      (d) {
        if (d is! String) return;
        try {
          final v = jsonDecode(d);
          if (v is Map<String, dynamic> && !_ctrl.isClosed) _ctrl.add(v);
        } catch (_) {}
      },
      onDone: _end,
      onError: (Object _) => _end(),
      cancelOnError: true,
    );
  }

  final WebSocket _ws;
  @override
  final String id;
  final StreamController<Map<String, dynamic>> _ctrl =
      StreamController<Map<String, dynamic>>();
  bool _closed = false;

  void _end() {
    _closed = true;
    if (!_ctrl.isClosed) _ctrl.close();
  }

  @override
  Stream<Map<String, dynamic>> get messages => _ctrl.stream;
  @override
  bool get isClosed => _closed;

  @override
  void send(Map<String, dynamic> message) {
    if (_closed) return;
    try {
      _ws.add(jsonEncode(message));
    } catch (_) {}
  }

  @override
  Future<void> close() async {
    _closed = true;
    try {
      await _ws.close();
    } catch (_) {}
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

/// "192.168.1.5" or "192.168.1.5:45679" (also host names) -> a host to dial.
DiscoveredHost? lanHostFromInput(String input) {
  final t = input.trim().replaceAll(RegExp(r'^ws://|/$'), '');
  if (t.isEmpty) return null;
  final parts = t.split(':');
  if (parts.length > 2) return null;
  final host = parts[0];
  if (!RegExp(r'^[A-Za-z0-9.\-]+$').hasMatch(host)) return null;
  var port = kLanPort;
  if (parts.length == 2) {
    final p = int.tryParse(parts[1]);
    if (p == null || p < 1 || p > 65535) return null;
    port = p;
  }
  return DiscoveredHost(
    id: '$host:$port',
    name: host,
    title: '',
    gameType: '',
    method: 'lan',
    address: host,
    port: port,
  );
}

/// Host side over the local network (home Wi-Fi without internet, or the
/// host phone's own hotspot): a WebSocket server plus a UDP beacon so the
/// other phones can find it without typing an address.
class LanHostTransport implements HostTransport {
  LanHostTransport({
    this.port = kLanPort,
    this.beaconPort = kLanBeaconPort,
    this.beaconTargets,
    this.bindAddress,
  });

  final int port;
  final int beaconPort;

  /// Override for tests; by default 255.255.255.255 and every x.y.z.255.
  final List<String>? beaconTargets;
  final InternetAddress? bindAddress;

  HttpServer? _server;
  RawDatagramSocket? _beacon;
  Timer? _timer;
  final StreamController<PeerConnection> _incoming =
      StreamController<PeerConnection>();
  List<String> _addresses = const [];

  @override
  Stream<PeerConnection> get incoming => _incoming.stream;
  @override
  List<String> get addresses => _addresses;

  @override
  Future<void> start(HostAdvert advert) async {
    final bind = bindAddress ?? InternetAddress.anyIPv4;
    try {
      _server = await HttpServer.bind(bind, port);
    } on SocketException {
      _server = await HttpServer.bind(bind, 0); // fixed port busy
    }
    final server = _server!;
    server.listen(_onRequest, onError: (Object _) {});
    final ips = await _localIps();
    _addresses = [for (final ip in ips) '$ip:${server.port}'];
    await _startBeacon(advert, ips, server.port);
  }

  void _onRequest(HttpRequest req) {
    if (req.uri.path == '/ws' && WebSocketTransformer.isUpgradeRequest(req)) {
      final who = req.connectionInfo?.remoteAddress.address ?? 'peer';
      WebSocketTransformer.upgrade(req)
          .then((ws) {
            if (!_incoming.isClosed) _incoming.add(WsPeer(ws, who));
          })
          .catchError((Object _) {});
    } else {
      req.response
        ..statusCode = HttpStatus.notFound
        ..close();
    }
  }

  Future<List<String>> _localIps() async {
    try {
      final ifs = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
      );
      return [
        for (final i in ifs)
          for (final a in i.addresses) a.address,
      ];
    } catch (_) {
      return const [];
    }
  }

  Future<void> _startBeacon(
    HostAdvert advert,
    List<String> ips,
    int wsPort,
  ) async {
    try {
      final sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      _beacon = sock;
      final targets =
          beaconTargets ??
          <String>{
            '255.255.255.255',
            for (final ip in ips)
              if (ip.split('.').length == 4)
                '${ip.split('.').take(3).join('.')}.255',
          }.toList();
      final bytes = utf8.encode(
        jsonEncode({
          'app': 'scorehub',
          'v': 1,
          'id': advert.roomId,
          'name': advert.hostName,
          'title': advert.title,
          'game': advert.gameType,
          'port': wsPort,
        }),
      );
      void tick() {
        for (final t in targets) {
          try {
            sock.send(bytes, InternetAddress(t), beaconPort);
          } catch (_) {}
        }
      }

      tick();
      _timer = Timer.periodic(
        const Duration(milliseconds: 1500),
        (_) => tick(),
      );
    } catch (_) {
      // no beacon (rare): players can still type the address
    }
  }

  @override
  Future<void> stop() async {
    _timer?.cancel();
    _beacon?.close();
    _beacon = null;
    final s = _server;
    _server = null;
    await s?.close(force: true);
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class LanClientTransport implements ClientTransport {
  LanClientTransport({this.beaconPort = kLanBeaconPort});
  final int beaconPort;

  RawDatagramSocket? _sock;
  StreamController<List<DiscoveredHost>>? _ctrl;
  Timer? _prune;
  final Map<String, DiscoveredHost> _hosts = {};
  final Map<String, DateTime> _lastSeen = {};

  @override
  Stream<List<DiscoveredHost>> discover() {
    unawaited(stopDiscovery());
    final ctrl = StreamController<List<DiscoveredHost>>(
      onCancel: stopDiscovery,
    );
    _ctrl = ctrl;
    _begin(ctrl);
    return ctrl.stream;
  }

  Future<void> _begin(StreamController<List<DiscoveredHost>> ctrl) async {
    try {
      final sock = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        beaconPort,
        reuseAddress: true,
      );
      _sock = sock;
      sock.listen((ev) {
        if (ev != RawSocketEvent.read) return;
        final d = sock.receive();
        if (d == null) return;
        try {
          final j = jsonDecode(utf8.decode(d.data));
          if (j is! Map || j['app'] != 'scorehub') return;
          final port = (j['port'] as num?)?.toInt();
          if (port == null) return;
          final id = '${d.address.address}:$port';
          final isNew = !_hosts.containsKey(id);
          _hosts[id] = DiscoveredHost(
            id: id,
            name: (j['name'] as String?) ?? '',
            title: (j['title'] as String?) ?? '',
            gameType: (j['game'] as String?) ?? '',
            method: 'lan',
            address: d.address.address,
            port: port,
          );
          _lastSeen[id] = DateTime.now();
          if (isNew && !ctrl.isClosed) ctrl.add(_hosts.values.toList());
        } catch (_) {}
      });
      _prune = Timer.periodic(const Duration(seconds: 2), (_) {
        final now = DateTime.now();
        final gone = [
          for (final e in _lastSeen.entries)
            if (now.difference(e.value) > const Duration(seconds: 6)) e.key,
        ];
        if (gone.isEmpty) return;
        for (final id in gone) {
          _hosts.remove(id);
          _lastSeen.remove(id);
        }
        if (!ctrl.isClosed) ctrl.add(_hosts.values.toList());
      });
      if (!ctrl.isClosed) ctrl.add(const []);
    } catch (e) {
      if (!ctrl.isClosed) ctrl.addError('جست‌وجوی شبکه محلی شروع نشد: $e');
    }
  }

  @override
  Future<void> stopDiscovery() async {
    _prune?.cancel();
    _sock?.close();
    _sock = null;
    _hosts.clear();
    _lastSeen.clear();
    final c = _ctrl;
    _ctrl = null;
    if (c != null && !c.isClosed) await c.close();
  }

  @override
  Future<PeerConnection> connect(DiscoveredHost host) async {
    final ws = await WebSocket.connect(
      'ws://${host.address}:${host.port ?? kLanPort}/ws',
    ).timeout(const Duration(seconds: 8));
    return WsPeer(ws, host.id);
  }
}
