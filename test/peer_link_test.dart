
import 'package:ai_chess/net/peer_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PeerMessage', () {
    test('encodes and decodes', () {
      final message = PeerMessage(PeerMessageType.move, {'uci': 'e2e4'});
      final decoded = PeerMessage.decode(message.encode());
      expect(decoded?.type, PeerMessageType.move);
      expect(decoded?.data['uci'], 'e2e4');
    });

    test('rejects junk', () {
      expect(PeerMessage.decode('not json'), isNull);
      expect(PeerMessage.decode('{"x":1}'), isNull);
      expect(PeerMessage.decode('[]'), isNull);
    });
  });

  group('direct link over loopback', () {
    late PeerLink host;
    late PeerLink guest;

    setUp(() {
      host = PeerLink();
      guest = PeerLink();
    });

    tearDown(() async {
      await host.close();
      await guest.close();
      host.dispose();
      guest.dispose();
    });

    test('handshake carries names and the host colour', () async {
      await host.host(port: 0, name: 'Хозяин', extra: {'hostColor': 'black'});
      expect(host.state, LinkState.listening);
      expect(host.boundPort, greaterThan(0));

      await guest.connect('127.0.0.1', port: host.boundPort, name: 'Гость');

      await _waitUntil(() => guest.peerHello['hostColor'] != null);
      expect(guest.isConnected, isTrue);
      expect(guest.peerName, 'Хозяин');
      expect(guest.peerHello['hostColor'], 'black');

      await _waitUntil(() => host.peerName.isNotEmpty);
      expect(host.peerName, 'Гость');
      expect(host.role, PeerRole.host);
      expect(guest.role, PeerRole.guest);
    });

    test('frames travel both ways and pings are hidden', () async {
      await host.host(port: 0);
      await guest.connect('127.0.0.1', port: host.boundPort);
      await _waitUntil(() => guest.isConnected && host.isConnected);

      final atGuest = <PeerMessage>[];
      final atHost = <PeerMessage>[];
      guest.messages.listen(atGuest.add);
      host.messages.listen(atHost.add);

      host.send(PeerMessage(PeerMessageType.move, {'uci': 'd2d4'}));
      host.send(PeerMessage(PeerMessageType.ping));
      guest.send(PeerMessage(PeerMessageType.move, {'uci': 'd7d5'}));

      await _waitUntil(() => atGuest.isNotEmpty && atHost.isNotEmpty);

      expect(atGuest.map((m) => m.type), [PeerMessageType.move]);
      expect(atGuest.single.data['uci'], 'd2d4');
      expect(atHost.single.data['uci'], 'd7d5');
    });

    test('a refused dial reports a readable error', () async {
      await expectLater(
        guest.connect('127.0.0.1', port: 1, timeout: const Duration(seconds: 2)),
        throwsA(anything),
      );
      expect(guest.state, LinkState.failed);
      expect(guest.errorText, isNotNull);
    });

    test('closing one side is noticed by the other', () async {
      await host.host(port: 0);
      await guest.connect('127.0.0.1', port: host.boundPort);
      await _waitUntil(() => guest.isConnected);

      await host.close();
      await _waitUntil(() => !guest.isConnected);
      expect(guest.isConnected, isFalse);
    });
  });
}

/// Polls [condition] until it holds or the timeout expires.
Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw StateError('Condition not met within $timeout');
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}
