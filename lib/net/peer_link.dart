import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Which end of the direct connection this device is.
enum PeerRole { host, guest }

enum LinkState { idle, listening, connecting, connected, closed, failed }

/// One protocol frame. Frames are newline-delimited JSON over TCP.
class PeerMessage {
  PeerMessage(this.type, [Map<String, dynamic>? data])
      : data = data ?? const {};

  final String type;
  final Map<String, dynamic> data;

  String encode() => jsonEncode({'t': type, ...data});

  static PeerMessage? decode(String line) {
    try {
      final decoded = jsonDecode(line);
      if (decoded is! Map<String, dynamic>) return null;
      final type = decoded['t'];
      if (type is! String) return null;
      final data = Map<String, dynamic>.from(decoded)..remove('t');
      return PeerMessage(type, data);
    } catch (_) {
      return null;
    }
  }

  @override
  String toString() => encode();
}

/// Protocol frame names.
abstract final class PeerMessageType {
  static const hello = 'hello';
  static const helloAck = 'hello_ack';
  static const move = 'move';
  static const resign = 'resign';
  static const drawOffer = 'draw_offer';
  static const drawAccept = 'draw_accept';
  static const drawDecline = 'draw_decline';
  static const rematch = 'rematch';
  static const rematchAck = 'rematch_ack';
  static const ping = 'ping';
  static const bye = 'bye';
}

/// A direct device-to-device link.
///
/// One player's device listens ([host]) and the other connects to it
/// ([connect]) — there is no server in the middle. Both devices must be able
/// to reach each other: the same Wi-Fi network or a phone hotspot. Across the
/// internet the listening side needs a reachable address (port forwarding or
/// a VPN such as Tailscale).
class PeerLink extends ChangeNotifier {
  PeerLink();

  static const int defaultPort = 42510;
  static const String protocol = 'ai_chess';
  static const int protocolVersion = 1;

  ServerSocket? _server;
  Socket? _socket;
  StreamSubscription<String>? _lines;
  Timer? _keepAlive;

  final StreamController<PeerMessage> _incoming =
      StreamController<PeerMessage>.broadcast();

  LinkState _state = LinkState.idle;
  PeerRole? _role;
  String? _errorText;
  String _peerName = '';
  Map<String, dynamic> _peerHello = const {};
  int _boundPort = defaultPort;

  LinkState get state => _state;
  PeerRole? get role => _role;
  String? get errorText => _errorText;
  String get peerName => _peerName;

  /// Fields the other device sent in its handshake (its name, and for a host
  /// the colour it chose).
  Map<String, dynamic> get peerHello => _peerHello;
  int get boundPort => _boundPort;
  bool get isConnected => _state == LinkState.connected;

  /// Frames received from the other device.
  Stream<PeerMessage> get messages => _incoming.stream;

  void _setState(LinkState value, {String? error}) {
    _state = value;
    _errorText = error;
    notifyListeners();
  }

  /// IPv4 addresses of this device that a peer could dial.
  static Future<List<String>> localAddresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        includeLoopback: false,
        type: InternetAddressType.IPv4,
      );
      return [
        for (final interface in interfaces)
          for (final address in interface.addresses) address.address,
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Starts listening. Completes once the socket is bound, not when a guest
  /// arrives — watch [state] for that.
  Future<void> host({
    int port = defaultPort,
    String name = 'Хост',
    Map<String, dynamic> extra = const {},
  }) async {
    await close(notify: false);
    _role = PeerRole.host;
    _setState(LinkState.listening);
    try {
      final server = await ServerSocket.bind(
        InternetAddress.anyIPv4,
        port,
        shared: false,
      );
      _server = server;
      _boundPort = server.port;
      notifyListeners();

      server.listen(
        (socket) {
          if (_socket != null) {
            // Only one opponent at a time.
            socket.destroy();
            return;
          }
          _attach(socket);
          send(PeerMessage(PeerMessageType.hello, {
            'app': protocol,
            'v': protocolVersion,
            'name': name,
            ...extra,
          }));
        },
        onError: (Object e) => _setState(LinkState.failed, error: '$e'),
      );
    } on SocketException catch (e) {
      _setState(LinkState.failed, error: _socketMessage(e));
      rethrow;
    }
  }

  /// Dials a listening device.
  Future<void> connect(
    String address, {
    int port = defaultPort,
    String name = 'Гость',
    Duration timeout = const Duration(seconds: 8),
  }) async {
    await close(notify: false);
    _role = PeerRole.guest;
    _setState(LinkState.connecting);
    try {
      final socket = await Socket.connect(address, port, timeout: timeout);
      _attach(socket);
      send(PeerMessage(PeerMessageType.helloAck, {
        'app': protocol,
        'v': protocolVersion,
        'name': name,
      }));
    } on SocketException catch (e) {
      _setState(LinkState.failed, error: _socketMessage(e));
      rethrow;
    } on TimeoutException {
      _setState(LinkState.failed, error: 'Устройство не ответило вовремя');
      rethrow;
    }
  }

  void _attach(Socket socket) {
    _socket = socket;
    socket.setOption(SocketOption.tcpNoDelay, true);

    // A peer that vanishes mid-write reports the failure on the sink, not on
    // the stream. Unconsumed, that surfaces as an unhandled error.
    unawaited(socket.done.then<void>(
      (_) {},
      onError: (Object error) {
        if (_state != LinkState.closed) {
          _setState(LinkState.closed, error: 'Соединение разорвано');
        }
      },
    ));
    _lines = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        if (line.trim().isEmpty) return;
        final message = PeerMessage.decode(line);
        if (message == null) return;
        if (message.type == PeerMessageType.ping) return;
        if (message.type == PeerMessageType.hello ||
            message.type == PeerMessageType.helloAck) {
          _peerHello = message.data;
          _peerName = (message.data['name'] as String?)?.trim() ?? '';
          _setState(LinkState.connected);
          return;
        }
        if (message.type == PeerMessageType.bye) {
          _incoming.add(message);
          close();
          return;
        }
        _incoming.add(message);
      },
      onError: (Object e) {
        _setState(LinkState.failed, error: '$e');
        close();
      },
      onDone: () {
        if (_state != LinkState.closed) {
          _setState(LinkState.closed, error: 'Соединение закрыто');
        }
        close();
      },
      cancelOnError: true,
    );

    _keepAlive?.cancel();
    _keepAlive = Timer.periodic(const Duration(seconds: 10), (_) {
      if (_socket == null) return;
      send(PeerMessage(PeerMessageType.ping));
    });

    _setState(LinkState.connected);
  }

  /// Sends a frame. Does nothing when there is no peer.
  void send(PeerMessage message) {
    final socket = _socket;
    if (socket == null) return;
    try {
      socket.write('${message.encode()}\n');
    } catch (e) {
      _setState(LinkState.failed, error: '$e');
    }
  }

  Future<void> close({bool notify = true}) async {
    _keepAlive?.cancel();
    _keepAlive = null;
    await _lines?.cancel();
    _lines = null;
    try {
      _socket?.destroy();
    } catch (_) {
      // already gone
    }
    _socket = null;
    _peerHello = const {};
    try {
      await _server?.close();
    } catch (_) {
      // already gone
    }
    _server = null;
    if (notify && _state != LinkState.failed) {
      _setState(LinkState.closed);
    }
  }

  static String _socketMessage(SocketException e) {
    final reason = e.osError?.message ?? e.message;
    if (e.osError?.errorCode == 98 || e.osError?.errorCode == 10048) {
      return 'Порт уже занят — выберите другой';
    }
    if (e.osError?.errorCode == 111 || e.osError?.errorCode == 10061) {
      return 'Хост отказал в соединении — он ещё не запустил игру?';
    }
    return reason.isEmpty ? 'Ошибка сети' : reason;
  }

  @override
  void dispose() {
    close(notify: false);
    _incoming.close();
    super.dispose();
  }
}
