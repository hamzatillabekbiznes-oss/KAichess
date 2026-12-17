import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../chess/types.dart';
import '../net/lan_discovery.dart';
import '../net/peer_link.dart';
import '../state/match_controller.dart';
import '../state/settings_store.dart';
import 'match_page.dart';

/// Sets up a direct game between two devices.
///
/// One device listens, the other dials it — there is no middle server, so the
/// two have to be able to reach each other (same Wi-Fi or a phone hotspot).
class OnlineLobbyPage extends StatefulWidget {
  const OnlineLobbyPage({
    super.key,
    required this.store,
    required this.controller,
  });

  final SettingsStore store;
  final MatchController controller;

  @override
  State<OnlineLobbyPage> createState() => _OnlineLobbyPageState();
}

class _OnlineLobbyPageState extends State<OnlineLobbyPage> {
  final PeerLink _link = PeerLink();
  final LanDiscovery _discovery = LanDiscovery();

  final TextEditingController _name =
      TextEditingController(text: 'Игрок');
  final TextEditingController _port =
      TextEditingController(text: '${PeerLink.defaultPort}');
  final TextEditingController _address = TextEditingController();

  PieceColor _hostColor = PieceColor.white;
  List<String> _localAddresses = const [];
  List<DiscoveredHost> _found = const [];
  bool _searching = false;
  bool _navigated = false;
  String? _notice;

  @override
  void initState() {
    super.initState();
    _link.addListener(_onLinkChanged);
    PeerLink.localAddresses().then((addresses) {
      if (mounted) setState(() => _localAddresses = addresses);
    });
  }

  @override
  void dispose() {
    _link.removeListener(_onLinkChanged);
    _discovery.stopResponder();
    _link.dispose();
    _name.dispose();
    _port.dispose();
    _address.dispose();
    super.dispose();
  }

  int get _portValue =>
      int.tryParse(_port.text.trim()) ?? PeerLink.defaultPort;

  void _onLinkChanged() {
    if (!mounted) return;
    setState(() {});
    // The host enters the game as soon as a guest arrives.
    if (_link.isConnected &&
        _link.role == PeerRole.host &&
        !_navigated) {
      _enterGame(_hostColor);
    }
  }

  Future<void> _startHosting() async {
    setState(() => _notice = null);
    try {
      await _link.host(
        port: _portValue,
        name: _name.text.trim().isEmpty ? 'Хост' : _name.text.trim(),
        extra: {'hostColor': _hostColor.name},
      );
      final announced = await _discovery.startResponder(
        name: _name.text.trim().isEmpty ? 'Хост' : _name.text.trim(),
        gamePort: _link.boundPort,
      );
      if (!mounted) return;
      setState(() {
        _notice = announced
            ? null
            : 'Автопоиск недоступен — сопернику придётся ввести адрес вручную.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = _link.errorText ?? '$e');
    }
  }

  Future<void> _search() async {
    setState(() {
      _searching = true;
      _found = const [];
    });
    final hosts = await LanDiscovery.search();
    if (!mounted) return;
    setState(() {
      _searching = false;
      _found = hosts;
      if (hosts.isEmpty) {
        _notice = 'Никого не нашли. Проверьте, что оба устройства в одной '
            'сети и соперник нажал «Открыть игру», либо введите адрес вручную.';
      }
    });
  }

  Future<void> _join(String address, int port) async {
    setState(() => _notice = null);
    try {
      await _link.connect(
        address,
        port: port,
        name: _name.text.trim().isEmpty ? 'Гость' : _name.text.trim(),
      );
      // Wait briefly for the host's handshake, which carries its colour.
      for (var i = 0; i < 30; i++) {
        if (_link.peerHello['hostColor'] != null) break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (!mounted || !_link.isConnected) break;
      }
      if (!mounted || !_link.isConnected) return;

      final hostColor = _link.peerHello['hostColor'] == PieceColor.black.name
          ? PieceColor.black
          : PieceColor.white;
      _enterGame(hostColor.opposite);
    } catch (e) {
      if (!mounted) return;
      setState(() => _notice = _link.errorText ?? '$e');
    }
  }

  void _enterGame(PieceColor localColor) {
    if (_navigated) return;
    _navigated = true;
    widget.controller.setupOnline(
      link: _link,
      localColor: localColor,
      opponentName: _link.peerName.isEmpty ? 'Соперник' : _link.peerName,
    );
    Navigator.of(context)
        .push(
      MaterialPageRoute<void>(
        builder: (_) => MatchPage(
          store: widget.store,
          controller: widget.controller,
          autoStart: true,
        ),
      ),
    )
        .then((_) {
      if (!mounted) return;
      _link.send(PeerMessage(PeerMessageType.bye));
      _link.close();
      _discovery.stopResponder();
      setState(() => _navigated = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final listening = _link.state == LinkState.listening;
    final connecting = _link.state == LinkState.connecting;

    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Игра по сети'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Создать игру'),
              Tab(text: 'Подключиться'),
            ],
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Ваше имя',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            if (_notice != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                child: Text(
                  _notice!,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  // ---------------------------------------------- host
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      Text(
                        'Ваше устройство станет сервером. Соперник подключается '
                        'к нему по адресу ниже.',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<PieceColor>(
                              initialValue: _hostColor,
                              decoration: const InputDecoration(
                                labelText: 'Вы играете',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: const [
                                DropdownMenuItem(
                                  value: PieceColor.white,
                                  child: Text('белыми'),
                                ),
                                DropdownMenuItem(
                                  value: PieceColor.black,
                                  child: Text('чёрными'),
                                ),
                              ],
                              onChanged: listening
                                  ? null
                                  : (value) => setState(
                                      () => _hostColor =
                                          value ?? PieceColor.white),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _port,
                              keyboardType: TextInputType.number,
                              enabled: !listening,
                              decoration: const InputDecoration(
                                labelText: 'порт',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (!listening)
                        FilledButton.icon(
                          icon: const Icon(Icons.wifi_tethering),
                          label: const Text('Открыть игру'),
                          onPressed: _startHosting,
                        )
                      else ...[
                        Row(
                          children: [
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child:
                                  CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text('Ждём соперника…',
                                  style: theme.textTheme.titleSmall),
                            ),
                            TextButton(
                              onPressed: () {
                                _discovery.stopResponder();
                                _link.close();
                              },
                              child: const Text('Отменить'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Адрес для соперника',
                                    style: theme.textTheme.labelLarge),
                                const SizedBox(height: 6),
                                if (_localAddresses.isEmpty)
                                  const Text('Адрес не определён')
                                else
                                  for (final address in _localAddresses)
                                    SelectableText(
                                      '$address : ${_link.boundPort}',
                                      style: const TextStyle(
                                        fontFamily: 'monospace',
                                        fontSize: 16,
                                      ),
                                    ),
                                const SizedBox(height: 6),
                                Text(
                                  'Если устройства в одной сети Wi-Fi или '
                                  'подключены к мобильной точке доступа, '
                                  'соперник найдёт игру кнопкой «Найти в сети».',
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  // --------------------------------------------- guest
                  ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      FilledButton.icon(
                        icon: _searching
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.search),
                        label: Text(_searching
                            ? 'Ищем…'
                            : 'Найти игру в этой сети'),
                        onPressed: _searching ? null : _search,
                      ),
                      const SizedBox(height: 8),
                      for (final host in _found)
                        Card(
                          child: ListTile(
                            leading: const Icon(Icons.sports_esports),
                            title: Text(host.name),
                            subtitle: Text('${host.address}:${host.port}'),
                            trailing: const Icon(Icons.login),
                            onTap: connecting
                                ? null
                                : () => _join(host.address, host.port),
                          ),
                        ),
                      const Divider(height: 28),
                      Text('Или введите адрес вручную',
                          style: theme.textTheme.labelLarge),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _address,
                              keyboardType: TextInputType.url,
                              decoration: const InputDecoration(
                                labelText: 'IP-адрес хоста',
                                hintText: '192.168.1.42',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: _port,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'порт',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        icon: connecting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.login),
                        label:
                            Text(connecting ? 'Подключаемся…' : 'Подключиться'),
                        onPressed: connecting || _address.text.trim().isEmpty
                            ? null
                            : () => _join(_address.text.trim(), _portValue),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
