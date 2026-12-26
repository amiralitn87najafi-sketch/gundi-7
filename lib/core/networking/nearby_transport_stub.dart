import 'dart:async';

import 'package:gundiness/core/networking/online_exceptions.dart';
import 'package:gundiness/core/networking/peer.dart';

/// Used instead of `nearby_transport.dart` when the Nearby plugin is not part
/// of the build (see `ci/disable_nearby.sh`). Same public names.
const bool kNearbyAvailable = false;
const String kNearbyService = 'ir.scorehub.rooms';

bool get nearbySupportedHere => false;

Future<void> ensureNearbyPermissions() async =>
    throw RoomException('Nearby در این نسخه برنامه فعال نیست.');

class NearbyHostTransport implements HostTransport {
  @override
  Stream<PeerConnection> get incoming => const Stream.empty();
  @override
  List<String> get addresses => const [];
  @override
  Future<void> start(HostAdvert advert) => ensureNearbyPermissions();
  @override
  Future<void> stop() async {}
}

class NearbyClientTransport implements ClientTransport {
  NearbyClientTransport({this.myName = 'player'});
  final String myName;
  @override
  Stream<List<DiscoveredHost>> discover() => Stream<List<DiscoveredHost>>.error(
    'Nearby در این نسخه برنامه فعال نیست.',
  );
  @override
  Future<PeerConnection> connect(DiscoveredHost host) =>
      ensureNearbyPermissions().then(
        (_) => throw RoomException('Nearby در این نسخه برنامه فعال نیست.'),
      );
  @override
  Future<void> stopDiscovery() async {}
}
