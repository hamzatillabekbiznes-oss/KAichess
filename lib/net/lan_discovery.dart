import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// A listening device found on the local network.
class DiscoveredHost {
  const DiscoveredHost({
    required this.address,
    required this.port,
    required this.name,
  });

  final String address;
  final int port;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is DiscoveredHost &&
      other.address == address &&
      other.port == port;

  @override
  int get hashCode => Object.hash(address, port);
}

/// UDP-broadcast discovery, so the guest does not have to type an address.
///
/// The host answers broadcast queries on [discoveryPort] with its name and
/// game port. Nothing leaves the local network.
class LanDiscovery {
  LanDiscovery();

  static const int discoveryPort = 42511;
  static const String _query = 'AI_CHESS_DISCOVER?';
  static const String _replyPrefix = 'AI_CHESS_HOST ';

  RawDatagramSocket? _responder;

  bool get isResponding => _responder != null;

  /// Starts answering discovery queries. Safe to call when UDP is blocked —
  /// the link still works by typed address.
  Future<bool> startResponder({
    required String name,
    required int gamePort,
  }) async {
    await stopResponder();
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: false,
      );
      socket.broadcastEnabled = true;
      _responder = socket;

      final payload = utf8.encode(
        '$_replyPrefix${jsonEncode({'name': name, 'port': gamePort})}',
      );

      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        if (!text.startsWith(_query)) return;
        socket.send(payload, datagram.address, datagram.port);
      });
      return true;
    } catch (_) {
      _responder = null;
      return false;
    }
  }

  Future<void> stopResponder() async {
    _responder?.close();
    _responder = null;
  }

  /// Broadcasts a query and collects answers for [timeout].
  static Future<List<DiscoveredHost>> search({
    Duration timeout = const Duration(seconds: 2),
  }) async {
    RawDatagramSocket? socket;
    final found = <DiscoveredHost>{};
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;

      final completer = Completer<void>();
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final text = utf8.decode(datagram.data, allowMalformed: true);
        if (!text.startsWith(_replyPrefix)) return;
        try {
          final decoded =
              jsonDecode(text.substring(_replyPrefix.length)) as Map;
          found.add(DiscoveredHost(
            address: datagram.address.address,
            port: (decoded['port'] as num?)?.toInt() ?? PeerPorts.game,
            name: (decoded['name'] as String?) ?? 'Хост',
          ));
        } catch (_) {
          // ignore malformed answers
        }
      });

      final query = utf8.encode(_query);
      for (final target in await _broadcastTargets()) {
        try {
          socket.send(query, target, discoveryPort);
        } catch (_) {
          // interface may not allow broadcast
        }
      }

      Timer(timeout, () {
        if (!completer.isCompleted) completer.complete();
      });
      await completer.future;
    } catch (_) {
      // discovery is best-effort
    } finally {
      socket?.close();
    }
    return found.toList();
  }

  /// The global broadcast address plus a per-interface one, because some
  /// platforms drop 255.255.255.255.
  static Future<List<InternetAddress>> _broadcastTargets() async {
    final targets = <InternetAddress>[InternetAddress('255.255.255.255')];
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          final parts = address.address.split('.');
          if (parts.length != 4) continue;
          targets.add(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
        }
      }
    } catch (_) {
      // fall back to the global address alone
    }
    return targets;
  }
}

abstract final class PeerPorts {
  static const int game = 42510;
}
