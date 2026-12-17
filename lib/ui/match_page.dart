import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../chess/move.dart';
import '../chess/types.dart';
import '../state/match_controller.dart';
import '../state/settings_store.dart';
import 'settings_page.dart';
import 'widgets/chess_board.dart';
import 'widgets/log_view.dart';
import 'widgets/move_history.dart';

/// The board screen, shared by every mode.
class MatchPage extends StatefulWidget {
  const MatchPage({
    super.key,
    required this.store,
    required this.controller,
    this.autoStart = false,
  });

  final SettingsStore store;
  final MatchController controller;

  /// Begin as soon as the screen opens (used by the human modes).
  final bool autoStart;

  @override
  State<MatchPage> createState() => _MatchPageState();
}

class _MatchPageState extends State<MatchPage> {
  bool? _flippedOverride;
  int? _selected;
  Set<int> _targets = const {};

  MatchController get controller => widget.controller;

  @override
  void initState() {
    super.initState();
    controller.addListener(_onControllerChanged);
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && controller.status == MatchStatus.idle) {
          controller.start();
        }
      });
    }
  }

  @override
  void dispose() {
    controller.removeListener(_onControllerChanged);
    super.dispose();
  }

  void _onControllerChanged() {
    // A move by either side invalidates the current selection.
    if (_selected != null && !controller.awaitsHumanMove) {
      setState(() {
        _selected = null;
        _targets = const {};
      });
    }
  }

  bool get _flipped =>
      _flippedOverride ??
      (controller.mode != GameMode.aiVsAi &&
          controller.localColor == PieceColor.black);

  void _copy(String text, String message) {
    Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _onSquareTap(int square) async {
    if (!controller.awaitsHumanMove) return;
    final position = controller.game.position;
    final legal = position.legalMoves();

    if (_selected != null) {
      final matches =
          legal.where((m) => m.from == _selected && m.to == square).toList();
      if (matches.isNotEmpty) {
        Move move = matches.first;
        if (matches.length > 1 && matches.first.promotion != null) {
          final kind = await askPromotion(context, position.turn);
          if (kind == null) return;
          move = matches.firstWhere(
            (m) => m.promotion == kind,
            orElse: () => matches.first,
          );
        }
        setState(() {
          _selected = null;
          _targets = const {};
        });
        controller.submitHumanMove(move);
        return;
      }
    }

    final piece = position.pieceAt(square);
    if (piece != null && piece.color == position.turn) {
      setState(() {
        _selected = square;
        _targets = legal
            .where((m) => m.from == square)
            .map((m) => m.to)
            .toSet();
      });
    } else {
      setState(() {
        _selected = null;
        _targets = const {};
      });
    }
  }

  Future<void> _confirmResign() async {
    final color = controller.mode == GameMode.humanVsHuman
        ? controller.game.position.turn
        : controller.localColor;
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Сдаться?'),
        content: Text('${controller.nameFor(color)} признаёт поражение.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Сдаться'),
          ),
        ],
      ),
    );
    if (yes ?? false) controller.resign(color);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.store, controller]),
      builder: (context, _) {
        final game = controller.game;

        return Scaffold(
          appBar: AppBar(
            title: Text(controller.mode.label),
            actions: [
              IconButton(
                tooltip: 'Перевернуть доску',
                icon: const Icon(Icons.swap_vert),
                onPressed: () =>
                    setState(() => _flippedOverride = !_flipped),
              ),
              if (controller.mode.hasAi)
                IconButton(
                  tooltip: 'Настройки',
                  icon: const Icon(Icons.settings),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SettingsPage(store: widget.store),
                    ),
                  ),
                ),
            ],
            bottom: controller.mode == GameMode.aiVsAi &&
                    controller.gamesTotal > 1
                ? PreferredSize(
                    preferredSize: const Size.fromHeight(34),
                    child: _ScoreStrip(controller: controller),
                  )
                : null,
          ),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 900;
                final side = isWide
                    ? math
                        .min(constraints.maxWidth * 0.52,
                            constraints.maxHeight - 170)
                        .clamp(220.0, 760.0)
                    : math
                        .min(constraints.maxWidth - 24,
                            constraints.maxHeight * 0.52)
                        .clamp(140.0, 620.0);

                final board = _BoardArea(
                  controller: controller,
                  side: side.toDouble(),
                  flipped: _flipped,
                  selected: _selected,
                  targets: _targets,
                  onSquareTap: _onSquareTap,
                );

                final panel = _SidePanel(
                  controller: controller,
                  onCopyPgn: () =>
                      _copy(controller.seriesPgn(), 'PGN скопирован в буфер'),
                  onCopyFen: () => _copy(
                      game.position.toFen(), 'FEN скопирован в буфер'),
                );

                if (isWide) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(flex: 5, child: Center(child: board)),
                      const VerticalDivider(width: 1),
                      Expanded(flex: 4, child: panel),
                    ],
                  );
                }
                return Column(
                  children: [
                    board,
                    const Divider(height: 1),
                    Expanded(child: panel),
                  ],
                );
              },
            ),
          ),
          bottomNavigationBar: _Controls(
            controller: controller,
            onResign: _confirmResign,
          ),
        );
      },
    );
  }
}

class _BoardArea extends StatelessWidget {
  const _BoardArea({
    required this.controller,
    required this.side,
    required this.flipped,
    required this.selected,
    required this.targets,
    required this.onSquareTap,
  });

  final MatchController controller;
  final double side;
  final bool flipped;
  final int? selected;
  final Set<int> targets;
  final void Function(int square) onSquareTap;

  @override
  Widget build(BuildContext context) {
    final topColor = flipped ? PieceColor.white : PieceColor.black;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PlayerBar(controller: controller, color: topColor),
          const SizedBox(height: 6),
          SizedBox(
            width: side,
            height: side,
            child: ChessBoardView(
              position: controller.game.position,
              lastMove: controller.lastMove,
              flipped: flipped,
              interactive: controller.awaitsHumanMove,
              selectedSquare: selected,
              targets: targets,
              onSquareTap: onSquareTap,
            ),
          ),
          const SizedBox(height: 6),
          _PlayerBar(controller: controller, color: topColor.opposite),
          const SizedBox(height: 8),
          _StatusLine(controller: controller),
        ],
      ),
    );
  }
}

class _ScoreStrip extends StatelessWidget {
  const _ScoreStrip({required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              'Партия ${controller.gameIndex} из ${controller.gamesTotal}',
              style: theme.textTheme.labelLarge,
            ),
          ),
          Text(
            'A ${controller.scoreA} : ${controller.scoreB} B'
            '   ничьих ${controller.draws}',
            style: theme.textTheme.labelLarge?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerBar extends StatelessWidget {
  const _PlayerBar({required this.controller, required this.color});

  final MatchController controller;
  final PieceColor color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isWhite = color == PieceColor.white;
    final seat = controller.seatKindFor(color);
    final toMove =
        controller.game.position.turn == color && !controller.game.isOver;
    final busy = toMove &&
        controller.status == MatchStatus.thinking &&
        seat != SeatKind.human;

    String subtitle;
    switch (seat) {
      case SeatKind.ai:
        subtitle = controller.aiConfigFor(color)?.info.title ?? 'ИИ';
      case SeatKind.human:
        subtitle = 'человек';
      case SeatKind.remote:
        subtitle = 'онлайн-соперник';
    }
    if (controller.mode == GameMode.aiVsAi) {
      final isA = (isWhite) == controller.aIsWhite;
      subtitle = '${isA ? 'A' : 'B'} · $subtitle';
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: toMove
            ? theme.colorScheme.primaryContainer.withValues(alpha: 0.45)
            : theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: toMove
              ? theme.colorScheme.primary
              : theme.colorScheme.outlineVariant,
          width: toMove ? 1.6 : 1,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color:
                  isWhite ? const Color(0xFFF7F3EC) : const Color(0xFF2B2B32),
              border: Border.all(color: theme.colorScheme.outline),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  controller.nameFor(color),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall,
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (busy)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final game = controller.game;

    String text;
    Color? color;
    if (game.isOver) {
      text = game.result.label;
      color = theme.colorScheme.primary;
    } else if (controller.awaitsHumanMove) {
      text = controller.mode == GameMode.humanVsHuman
          ? 'Ход: ${controller.nameFor(game.position.turn)}'
          : 'Ваш ход';
    } else {
      switch (controller.status) {
        case MatchStatus.idle:
          text = 'Готово к старту';
        case MatchStatus.thinking:
          text = '${controller.thinkingName} думает…';
        case MatchStatus.paused:
          text = 'Пауза';
        case MatchStatus.finished:
          text = 'Партия завершена';
      }
    }
    if (controller.error != null) {
      text = controller.error!;
      color = theme.colorScheme.error;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (controller.drawOffered)
          Card(
            margin: const EdgeInsets.only(bottom: 6),
            color: theme.colorScheme.secondaryContainer,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(
                children: [
                  const Expanded(child: Text('Соперник предлагает ничью')),
                  TextButton(
                    onPressed: () => controller.answerDraw(false),
                    child: const Text('Нет'),
                  ),
                  FilledButton(
                    onPressed: () => controller.answerDraw(true),
                    child: const Text('Принять'),
                  ),
                ],
              ),
            ),
          ),
        Row(
          children: [
            Expanded(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: color),
              ),
            ),
            if (game.position.inCheck && !game.isOver)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Chip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('шах'),
                  labelStyle: theme.textTheme.labelSmall,
                  backgroundColor: theme.colorScheme.errorContainer,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SidePanel extends StatelessWidget {
  const _SidePanel({
    required this.controller,
    required this.onCopyPgn,
    required this.onCopyFen,
  });

  final MatchController controller;
  final VoidCallback onCopyPgn;
  final VoidCallback onCopyFen;

  @override
  Widget build(BuildContext context) {
    final showLog = controller.mode.hasAi || controller.mode == GameMode.online;
    return DefaultTabController(
      length: showLog ? 3 : 2,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TabBar(
                  tabs: [
                    const Tab(text: 'Ходы'),
                    if (showLog) const Tab(text: 'Лог'),
                    const Tab(text: 'Партии'),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Копировать FEN',
                icon: const Icon(Icons.my_location, size: 20),
                onPressed: onCopyFen,
              ),
              IconButton(
                tooltip: 'Копировать PGN',
                icon: const Icon(Icons.copy_all, size: 20),
                onPressed: onCopyPgn,
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                MoveHistoryView(game: controller.game),
                if (showLog) LogView(entries: controller.log),
                _RecordsView(controller: controller),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecordsView extends StatelessWidget {
  const _RecordsView({required this.controller});

  final MatchController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final records = controller.records;
    if (records.isEmpty) {
      return Center(
        child: Text(
          'Сыгранных партий пока нет',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: records.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final record = records[records.length - 1 - index];
        return ListTile(
          dense: true,
          title: Text('Партия ${record.index}: ${record.result.score}'),
          subtitle: Text(
            '${record.whiteName} — ${record.blackName}\n'
            '${record.result.label}, полуходов ${record.plies}',
          ),
          isThreeLine: true,
          trailing: IconButton(
            tooltip: 'Копировать PGN партии',
            icon: const Icon(Icons.copy, size: 18),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: record.pgn));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('PGN партии ${record.index} скопирован'),
                  duration: const Duration(seconds: 2),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({required this.controller, required this.onResign});

  final MatchController controller;
  final VoidCallback onResign;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final status = controller.status;
    final mode = controller.mode;
    final ready = controller.isReady;
    final missing = controller.missingRequirements;
    final gameOver = controller.game.isOver;

    final primaryLabel = switch (status) {
      MatchStatus.thinking => mode.hasAi && !controller.awaitsHumanMove
          ? 'Пауза'
          : 'Идёт партия',
      MatchStatus.paused => 'Продолжить',
      MatchStatus.finished => 'Ещё партия',
      MatchStatus.idle => 'Старт',
    };

    VoidCallback? primaryAction;
    if (ready) {
      switch (status) {
        case MatchStatus.thinking:
          primaryAction = (mode.hasAi && !controller.awaitsHumanMove)
              ? controller.pause
              : null;
        case MatchStatus.paused:
          primaryAction = controller.resume;
        case MatchStatus.finished:
          primaryAction = () => controller.rematch();
        case MatchStatus.idle:
          primaryAction = controller.start;
      }
    }

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!ready && missing.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Icon(Icons.error_outline,
                        size: 16, color: theme.colorScheme.error),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'Не хватает: ${missing.join(', ')}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: Icon(
                      status == MatchStatus.thinking && mode.hasAi
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                    label: Text(primaryLabel, overflow: TextOverflow.ellipsis),
                    onPressed: primaryAction,
                  ),
                ),
                const SizedBox(width: 8),
                if (controller.canTakeBack)
                  IconButton.outlined(
                    tooltip: 'Ход назад',
                    icon: const Icon(Icons.undo),
                    onPressed: controller.takeBack,
                  ),
                if (mode == GameMode.online && !gameOver)
                  IconButton.outlined(
                    tooltip: 'Предложить ничью',
                    icon: const Icon(Icons.handshake_outlined),
                    onPressed: controller.offerDraw,
                  ),
                if (mode.hasHuman && !gameOver)
                  IconButton.outlined(
                    tooltip: 'Сдаться',
                    icon: const Icon(Icons.flag_outlined),
                    onPressed: onResign,
                  ),
                if (mode == GameMode.aiVsAi) ...[
                  IconButton.outlined(
                    tooltip: 'Стоп',
                    icon: const Icon(Icons.stop),
                    onPressed: controller.isRunning ? controller.stop : null,
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    tooltip: 'Сброс',
                    icon: const Icon(Icons.restart_alt),
                    onPressed:
                        controller.isRunning ? null : controller.resetSeries,
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
