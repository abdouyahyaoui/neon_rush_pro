import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flame/game.dart';
import '../core/theme.dart';
import '../data/run_result.dart';
import '../data/save_service.dart';
import '../game/neon_rush_game.dart';

class GameScreen extends StatefulWidget {
  const GameScreen({super.key});
  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> with WidgetsBindingObserver {
  late final NeonRushGame game;
  final _keys = <LogicalKeyboardKey>{};
  final _result = ValueNotifier<RunResult?>(null);
  bool _newBest = false;

  // Floating virtual joystick state
  int? _pointer;
  Offset? _origin;
  Offset _knob = Offset.zero;
  static const _maxR = 56.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    game = NeonRushGame(onRunEnded: _onRunEnded);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // Auto-pause when the app is backgrounded / interrupted.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) game.pauseGame();
  }

  Future<void> _onRunEnded(RunResult r) async {
    final best = await SaveService.instance.recordRun(r);
    if (!mounted) return;
    _newBest = best;
    _result.value = r;
  }

  void _restart() {
    _result.value = null;
    game.startRun();
  }

  // ----- input -----
  void _updateKeyAxis() {
    double dx = 0, dy = 0;
    if (_keys.contains(LogicalKeyboardKey.arrowLeft) || _keys.contains(LogicalKeyboardKey.keyA)) dx -= 1;
    if (_keys.contains(LogicalKeyboardKey.arrowRight) || _keys.contains(LogicalKeyboardKey.keyD)) dx += 1;
    if (_keys.contains(LogicalKeyboardKey.arrowUp) || _keys.contains(LogicalKeyboardKey.keyW)) dy -= 1;
    if (_keys.contains(LogicalKeyboardKey.arrowDown) || _keys.contains(LogicalKeyboardKey.keyS)) dy += 1;
    var v = Offset(dx, dy);
    if (v.distance > 1) v = v / v.distance;
    game.axis = v;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (e is KeyDownEvent) {
      _keys.add(e.logicalKey);
      if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.keyP) {
        game.phase.value == GamePhase.paused ? game.resumeGame() : game.pauseGame();
      }
    } else if (e is KeyUpEvent) {
      _keys.remove(e.logicalKey);
    }
    _updateKeyAxis();
    return KeyEventResult.handled;
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null || game.phase.value != GamePhase.running) return;
    setState(() {
      _pointer = e.pointer;
      _origin = e.localPosition;
      _knob = Offset.zero;
    });
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer != _pointer || _origin == null) return;
    var d = e.localPosition - _origin!;
    if (d.distance > _maxR) d = d / d.distance * _maxR;
    var a = d / _maxR;
    if (a.distance < 0.12) a = Offset.zero; // dead zone
    game.axis = a;
    setState(() => _knob = d);
  }

  void _up(PointerEvent e) {
    if (e.pointer != _pointer) return;
    game.axis = Offset.zero;
    setState(() {
      _pointer = null;
      _origin = null;
      _knob = Offset.zero;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Focus(
        autofocus: true,
        onKeyEvent: _onKey,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _up,
          child: Stack(children: [
            Positioned.fill(child: GameWidget(game: game)),
            if (_origin != null) _joystick(),
            SafeArea(child: _hud()),
            ValueListenableBuilder<GamePhase>(
              valueListenable: game.phase,
              builder: (_, p, __) => p == GamePhase.paused ? _pauseMenu() : const SizedBox.shrink(),
            ),
            ValueListenableBuilder<RunResult?>(
              valueListenable: _result,
              builder: (_, r, __) => r == null ? const SizedBox.shrink() : _gameOver(r),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _joystick() => Positioned(
        left: _origin!.dx - _maxR,
        top: _origin!.dy - _maxR,
        child: IgnorePointer(
          child: SizedBox(
            width: _maxR * 2,
            height: _maxR * 2,
            child: Stack(alignment: Alignment.center, children: [
              Container(
                decoration: BoxDecoration(
                    shape: BoxShape.circle, border: Border.all(color: Neon.cyan.withAlpha(110), width: 2)),
              ),
              Transform.translate(
                offset: _knob,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(shape: BoxShape.circle, color: Neon.cyan.withAlpha(170), boxShadow: [
                    BoxShadow(color: Neon.cyan.withAlpha(150), blurRadius: 12),
                  ]),
                ),
              ),
            ]),
          ),
        ),
      );

  Widget _hud() => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
        child: Column(children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                ValueListenableBuilder<int>(
                  valueListenable: game.score,
                  builder: (_, v, __) => Text('$v', style: Neon.title(28)),
                ),
                ValueListenableBuilder<int>(
                  valueListenable: game.combo,
                  builder: (_, c, __) => Text(c >= 4 ? 'COMBO x$c' : '',
                      style: const TextStyle(color: Neon.magenta, fontWeight: FontWeight.w800, letterSpacing: 2)),
                ),
              ]),
            ),
            ValueListenableBuilder<int>(
              valueListenable: game.coinsRun,
              builder: (_, c, __) => Row(children: [
                const Icon(Icons.monetization_on, color: Neon.gold, size: 18),
                const SizedBox(width: 4),
                Text('$c', style: const TextStyle(color: Neon.gold, fontWeight: FontWeight.bold)),
              ]),
            ),
            const SizedBox(width: 10),
            GestureDetector(
              onTap: game.pauseGame,
              child: const Icon(Icons.pause_circle_outline, color: Colors.white70, size: 30),
            ),
          ]),
          const SizedBox(height: 6),
          Row(children: [
            ValueListenableBuilder<int>(
              valueListenable: game.hp,
              builder: (_, hp, __) => Row(
                  children: List.generate(
                      NeonRushGame.maxHp,
                      (i) => Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: Icon(Icons.favorite, size: 20, color: i < hp ? Neon.danger : Colors.white12),
                          ))),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ValueListenableBuilder<double>(
                valueListenable: game.energy,
                builder: (_, e, __) => ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: e / 100,
                    minHeight: 8,
                    backgroundColor: Colors.white10,
                    color: game.overdrive.value ? Neon.gold : Neon.purple,
                  ),
                ),
              ),
            ),
          ]),
        ]),
      );

  Widget _panel(List<Widget> children) => Positioned.fill(
        child: Container(
          color: Colors.black.withAlpha(190),
          alignment: Alignment.center,
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      );

  Widget _pauseMenu() => _panel([
        Text('PAUSED', style: Neon.title(34)),
        const SizedBox(height: 28),
        NeonButton('RESUME', onTap: game.resumeGame),
        const SizedBox(height: 14),
        NeonButton('RESTART', onTap: _restart, color: Neon.purple),
        const SizedBox(height: 14),
        NeonButton('MENU', onTap: () => Navigator.of(context).pop(), color: Neon.magenta),
      ]);

  Widget _gameOver(RunResult r) => _panel([
        Text('GAME OVER', style: Neon.title(32, color: Neon.danger)),
        const SizedBox(height: 18),
        if (_newBest) Text('NEW BEST!', style: Neon.title(16, color: Neon.gold)),
        Text('${r.score}', style: Neon.title(48)),
        const SizedBox(height: 8),
        Text('+${r.coins} coins   •   ${r.seconds.toStringAsFixed(0)}s   •   max combo ${r.maxCombo}',
            style: const TextStyle(color: Colors.white70)),
        const SizedBox(height: 4),
        Text('Best: ${SaveService.instance.bestScore}', style: const TextStyle(color: Colors.white54)),
        const SizedBox(height: 28),
        NeonButton('PLAY AGAIN', onTap: _restart),
        const SizedBox(height: 14),
        NeonButton('MENU', onTap: () => Navigator.of(context).pop(), color: Neon.magenta),
      ]);
}
