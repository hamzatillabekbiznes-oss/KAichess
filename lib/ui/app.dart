import 'package:material_ui/material_ui.dart';

import '../state/match_controller.dart';
import '../state/settings_store.dart';
import 'home_page.dart';

class AiChessApp extends StatefulWidget {
  const AiChessApp({super.key});

  @override
  State<AiChessApp> createState() => _AiChessAppState();
}

class _AiChessAppState extends State<AiChessApp> {
  late final SettingsStore _store = SettingsStore();
  late final MatchController _controller = MatchController(_store);
  late final Future<void> _ready = _store.load();

  @override
  void dispose() {
    _controller.dispose();
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF6B8AFD);
    return MaterialApp(
      title: 'Шахматы ИИ против ИИ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: seed),
        useMaterial3: true,
      ),
      darkTheme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      themeMode: ThemeMode.dark,
      home: FutureBuilder<void>(
        future: _ready,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return HomePage(store: _store, controller: _controller);
        },
      ),
    );
  }
}
