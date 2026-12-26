import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/peer.dart';
import 'package:nearby_connections/nearby_connections.dart';
import 'package:permission_handler/permission_handler.dart';

/// Real Nearby Connections (Bluetooth + Wi-Fi Direct, Android only).
/// `ci/disable_nearby.sh` swaps this file for the stub if the plugin ever
/// breaks the build.
const bool kNearbyAvailable = true;
const String kNearbyService = 'ir.scorehub.rooms';

bool get nearbySupportedHere => Platform.isAndroid;

Future<void> ensureNearbyPermissions() async {
  if (!Platform.isAndroid) {
    throw RoomException('Nearby فقط روی اندروید پشتیبانی می‌شود.');
  }
  final loc = await Permission.location.request();
  final scan = await Permission.bluetoothScan.request();
  await Permission.bluetoothAdvertise.request();
  await Permission.bluetoothConnect.request();
  await Permission.nearbyWifiDevices.request();
  // Android 12+ needs the Bluetooth ones, older versions need location.
  if (!loc.isGranted && !scan.isGranted) {
    throw RoomException(
      'مجوزهای Bluetooth و مکان داده نشد. از تنظیمات گوشی برای برنامه فعالشان کنید.',
    );
  }
}

class _Router {
  static final Map<String, _NearbyPeer> peers = {};
  static void onPayload(String endpointId, Payload p) {
    final b = p.bytes;
    if (p.type == PayloadType.BYTES && b != null)
      peers[endpointId]?._receive(b);
  }
}

class _NearbyPeer implements PeerConnection {
  _NearbyPeer(this.id) {
    _Router.peers[id] = this;
  }

  @override
  final String id;
  final StreamController<Map<String, dynamic>> _ctrl =
      StreamController<Map<String, dynamic>>();
  bool _closed = false;

  void _receive(Uint8List bytes) {
    try {
      final v = jsonDecode(utf8.decode(bytes));
      if (v is Map<String, dynamic> && !_ctrl.isClosed) _ctrl.add(v);
    } catch (_) {}
  }

  void remoteClosed() {
    if (_closed) return;
    _closed = true;
    _Router.peers.remove(id);
    if (!_ctrl.isClosed) _ctrl.close();
  }

  @override
  Stream<Map<String, dynamic>> get messages => _ctrl.stream;
  @override
  bool get isClosed => _closed;

  @override
  void send(Map<String, dynamic> message) {
    if (_closed) return;
    final bytes = Uint8List.fromList(utf8.encode(jsonEncode(message)));
    if (bytes.length > 30000)
      return; // Nearby byte payloads are limited to 32 KB
    Nearby().sendBytesPayload(id, bytes).catchError((Object _) {});
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _Router.peers.remove(id);
    try {
      await Nearby().disconnectFromEndpoint(id);
    } catch (_) {}
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}

class NearbyHostTransport implements HostTransport {
  final StreamController<PeerConnection> _incoming =
      StreamController<PeerConnection>();

  @override
  Stream<PeerConnection> get incoming => _incoming.stream;
  @override
  List<String> get addresses => const [];

  @override
  Future<void> start(HostAdvert advert) async {
    await ensureNearbyPermissions();
    bool ok;
    try {
      ok = await Nearby().startAdvertising(
        advert.hostName,
        Strategy.P2P_STAR,
        onConnectionInitiated: (id, info) {
          Nearby().acceptConnection(id, onPayLoadRecieved: _Router.onPayload);
        },
        onConnectionResult: (id, status) {
          if (status == Status.CONNECTED && !_incoming.isClosed) {
            _incoming.add(_NearbyPeer(id));
          }
        },
        onDisconnected: (id) => _Router.peers[id]?.remoteClosed(),
        serviceId: kNearbyService,
      );
    } catch (e) {
      throw RoomException(
        'شروع Nearby ممکن نشد ($e). Bluetooth، مجوزها و GPS را بررسی کنید.',
      );
    }
    if (!ok) {
      throw RoomException(
        'شروع Nearby ممکن نشد. Bluetooth، مجوزها و GPS را بررسی کنید.',
      );
    }
  }

  @override
  Future<void> stop() async {
    try {
      await Nearby().stopAdvertising();
      await Nearby().stopAllEndpoints();
    } catch (_) {}
    if (!_incoming.isClosed) await _incoming.close();
  }
}

class NearbyClientTransport implements ClientTransport {
  NearbyClientTransport({this.myName = 'player'});
  final String myName;

  final Map<String, DiscoveredHost> _hosts = {};
  StreamController<List<DiscoveredHost>>? _ctrl;

  void _emit() {
    final c = _ctrl;
    if (c != null && !c.isClosed) c.add(_hosts.values.toList());
  }

  @override
  Stream<List<DiscoveredHost>> discover() {
    final ctrl = StreamController<List<DiscoveredHost>>();
    _ctrl = ctrl;
    _begin(ctrl);
    return ctrl.stream;
  }

  Future<void> _begin(StreamController<List<DiscoveredHost>> ctrl) async {
    try {
      await ensureNearbyPermissions();
      await Nearby().startDiscovery(
        myName,
        Strategy.P2P_STAR,
        onEndpointFound: (id, name, serviceId) {
          _hosts[id] = DiscoveredHost(
            id: id,
            name: name,
            title: '',
            gameType: '',
            method: 'nearby',
          );
          _emit();
        },
        onEndpointLost: (id) {
          if (id != null) _hosts.remove(id);
          _emit();
        },
        serviceId: kNearbyService,
      );
      if (!ctrl.isClosed) ctrl.add(const []);
    } catch (e) {
      if (!ctrl.isClosed)
        ctrl.addError(
          e is RoomException ? e.message : 'جست‌وجوی Nearby شروع نشد: $e',
        );
    }
  }

  @override
  Future<void> stopDiscovery() async {
    try {
      await Nearby().stopDiscovery();
    } catch (_) {}
    _hosts.clear();
    final c = _ctrl;
    _ctrl = null;
    if (c != null && !c.isClosed) await c.close();
  }

  @override
  Future<PeerConnection> connect(DiscoveredHost host) async {
    final done = Completer<PeerConnection>();
    try {
      await Nearby().requestConnection(
        myName,
        host.id,
        onConnectionInitiated: (id, info) {
          Nearby().acceptConnection(id, onPayLoadRecieved: _Router.onPayload);
        },
        onConnectionResult: (id, status) {
          if (done.isCompleted) return;
          if (status == Status.CONNECTED) {
            done.complete(_NearbyPeer(id));
          } else {
            done.completeError(RoomException('میزبان اتصال را نپذیرفت.'));
          }
        },
        onDisconnected: (id) => _Router.peers[id]?.remoteClosed(),
      );
    } catch (e) {
      if (!done.isCompleted)
        done.completeError(RoomException('اتصال Nearby ممکن نشد ($e).'));
    }
    return done.future.timeout(const Duration(seconds: 20));
  }
}
