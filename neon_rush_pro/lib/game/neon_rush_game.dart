import 'dart:math';
import 'dart:ui';
import 'package:flame/game.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../data/run_result.dart';
import '../data/save_service.dart';

enum GamePhase { running, paused, over }

class _Hazard {
  _Hazard(this.pos, this.vel, this.r, this.kind, [this.phase = 0]);
  Offset pos;
  Offset vel;
  double r;
  int kind; // 0 drifter, 1 sine, 2 chaser
  double phase;
  double age = 0;
}

class _Pickup {
  _Pickup(this.pos, this.vel, this.r, this.energy);
  Offset pos;
  Offset vel;
  double r;
  bool energy;
}

class _Particle {
  _Particle(this.pos, this.vel, this.life, this.color, this.size) : maxLife = life;
  Offset pos;
  Offset vel;
  double life;
  final double maxLife;
  final Color color;
  final double size;
}

Color _a(Color c, double a) => c.withAlpha((a.clamp(0.0, 1.0) * 255).round());

/// Core endless dodge-and-collect game. All gameplay is drawn directly on the
/// Flame canvas (no per-entity component overhead) for stable FPS on low-end
/// devices. Collision uses circle-vs-circle tests.
class NeonRushGame extends FlameGame {
  NeonRushGame({required this.onRunEnded, this.accent = const Color(0xFF00F0FF)});

  final void Function(RunResult) onRunEnded;
  final Color accent;

  // HUD state (listened to by Flutter widgets)
  final phase = ValueNotifier<GamePhase>(GamePhase.running);
  final score = ValueNotifier<int>(0);
  final hp = ValueNotifier<int>(maxHp);
  final coinsRun = ValueNotifier<int>(0);
  final combo = ValueNotifier<int>(0);
  final energy = ValueNotifier<double>(0);
  final overdrive = ValueNotifier<bool>(false);

  static const maxHp = 3;

  /// Movement input in [-1, 1] on each axis, set by the touch joystick / keys.
  Offset axis = Offset.zero;

  final _rng = Random();
  final _hazards = <_Hazard>[];
  final _pickups = <_Pickup>[];
  final _particles = <_Particle>[];
  final _trail = <Offset>[];
  final _stars = <Offset>[];
  final _paint = Paint();

  late Offset _pos;
  Offset _vel = Offset.zero;
  double _shortSide = 400;

  double _time = 0;
  double _spawnT = 0;
  double _pickupT = 0;
  double _invuln = 0;
  double _shake = 0;
  double _comboT = 0;
  double _overdriveT = 0;
  double _gridScroll = 0;
  double _scoreAcc = 0;
  int _score = 0;
  int _coins = 0;
  int _energyCount = 0;
  int _maxCombo = 0;
  String _runId = '';

  double get difficulty => 1 + _time / 18;
  double get _pr => (_shortSide * 0.04).clamp(13.0, 22.0).toDouble();
  int get multiplier => min(5, 1 + combo.value ~/ 4) * (overdrive.value ? 2 : 1);

  @override
  Future<void> onLoad() async {
    startRun();
  }

  @override
  void onGameResize(Vector2 s) {
    super.onGameResize(s);
    _shortSide = min(s.x, s.y);
    _stars
      ..clear()
      ..addAll(List.generate(40, (_) => Offset(_rng.nextDouble() * s.x, _rng.nextDouble() * s.y)));
  }

  void startRun() {
    _hazards.clear();
    _pickups.clear();
    _particles.clear();
    _trail.clear();
    _pos = Offset(size.x / 2, size.y * 0.78);
    _vel = Offset.zero;
    _time = _spawnT = _pickupT = _shake = _comboT = _overdriveT = _scoreAcc = 0;
    _invuln = 1.0;
    _score = _coins = _energyCount = _maxCombo = 0;
    _runId = '${DateTime.now().microsecondsSinceEpoch}-${_rng.nextInt(1 << 30)}';
    score.value = 0;
    hp.value = maxHp;
    coinsRun.value = 0;
    combo.value = 0;
    energy.value = 0;
    overdrive.value = false;
    phase.value = GamePhase.running;
    resumeEngine();
  }

  void pauseGame() {
    if (phase.value != GamePhase.running) return;
    phase.value = GamePhase.paused;
    axis = Offset.zero;
    pauseEngine();
  }

  void resumeGame() {
    if (phase.value != GamePhase.paused) return;
    phase.value = GamePhase.running;
    resumeEngine();
  }

  // ------------------------------------------------------------------ update
  @override
  void update(double dt) {
    super.update(dt);
    if (phase.value != GamePhase.running) return;
    dt = min(dt, 0.05); // avoid tunnelling after a frame hitch
    _time += dt;
    _gridScroll = (_gridScroll + dt * (120 + difficulty * 30)) % 60;
    _shake = max(0.0, _shake - dt * 1.6);
    _invuln = max(0.0, _invuln - dt);

    _movePlayer(dt);
    _spawn(dt);
    _updateEntities(dt);
    _updateCombo(dt);

    // Survival score: 10/s x multiplier.
    _scoreAcc += dt * 10 * multiplier;
    if (_scoreAcc >= 1) {
      final whole = _scoreAcc.floor();
      _score += whole;
      _scoreAcc -= whole;
      score.value = _score;
    }
  }

  void _movePlayer(double dt) {
    final speed = _shortSide * 1.05;
    final target = axis * speed;
    _vel = Offset.lerp(_vel, target, min(1.0, dt * 14))!;
    _pos += _vel * dt;
    final r = _pr;
    _pos = Offset(_pos.dx.clamp(r, size.x - r).toDouble(), _pos.dy.clamp(r + 70, size.y - r).toDouble());
    _trail.add(_pos);
    if (_trail.length > 12) _trail.removeAt(0);
  }

  void _spawn(double dt) {
    _spawnT -= dt;
    if (_spawnT <= 0) {
      _spawnT = max(0.22, 0.85 - 0.05 * difficulty);
      _spawnPattern();
    }
    _pickupT -= dt;
    if (_pickupT <= 0) {
      _pickupT = 1.1 + _rng.nextDouble() * 0.9;
      final x = _rng.nextDouble() * (size.x - 60) + 30;
      final energy = _rng.nextDouble() < 0.18;
      _pickups.add(_Pickup(Offset(x, -20), Offset(0, size.y * 0.22), energy ? 11 : 9, energy));
    }
  }

  void _spawnPattern() {
    final d = difficulty;
    final fall = size.y * (0.26 + 0.025 * d).clamp(0.26, 0.7).toDouble();
    final r = _shortSide * (0.028 + _rng.nextDouble() * 0.03);
    final roll = _rng.nextDouble();
    if (roll < 0.45 || d < 1.6) {
      _hazards.add(_Hazard(Offset(_rng.nextDouble() * size.x, -r), Offset(0, fall), r, 0));
    } else if (roll < 0.7) {
      // Wall of blocks with one guaranteed gap wide enough for the player.
      final n = 7;
      final slot = size.x / n;
      final gap = _rng.nextInt(n);
      for (var i = 0; i < n; i++) {
        if ((i - gap).abs() <= 0) continue;
        if (i == gap + 1 && n > 5 && d < 3) continue; // wider gap early on
        _hazards.add(_Hazard(Offset(slot * (i + 0.5), -slot * 0.4), Offset(0, fall * 0.8), slot * 0.36, 0));
      }
    } else if (roll < 0.88) {
      _hazards.add(_Hazard(Offset(_rng.nextDouble() * size.x, -r), Offset(0, fall * 0.85), r, 1,
          _rng.nextDouble() * pi * 2));
    } else if (d > 2.5) {
      final left = _rng.nextBool();
      _hazards.add(_Hazard(Offset(left ? -r : size.x + r, size.y * (0.15 + _rng.nextDouble() * 0.3)),
          Offset.zero, r * 0.9, 2));
    }
  }

  void _updateEntities(double dt) {
    final pr = _pr;
    for (var i = _hazards.length - 1; i >= 0; i--) {
      final h = _hazards[i];
      h.age += dt;
      if (h.kind == 1) {
        h.pos += Offset(sin(h.age * 3 + h.phase) * _shortSide * 0.45 * dt, h.vel.dy * dt);
      } else if (h.kind == 2) {
        final to = _pos - h.pos;
        final dist = max(1.0, to.distance);
        final sp = _shortSide * (0.32 + 0.02 * difficulty);
        h.vel = Offset.lerp(h.vel, to / dist * sp, min(1.0, dt * 1.8))!;
        h.pos += h.vel * dt;
        if (h.age > 7) h.r *= 0.97; // chasers fizzle out
        if (h.age > 9) {
          _hazards.removeAt(i);
          continue;
        }
      } else {
        h.pos += h.vel * dt;
      }
      if (h.pos.dy > size.y + h.r * 2 || h.pos.dx < -80 || h.pos.dx > size.x + 80) {
        _hazards.removeAt(i);
        continue;
      }
      if ((h.pos - _pos).distance < pr + h.r * 0.85) {
        _hazards.removeAt(i);
        _onHit(h.pos);
        if (phase.value != GamePhase.running) return;
      }
    }

    for (var i = _pickups.length - 1; i >= 0; i--) {
      final p = _pickups[i];
      p.pos += p.vel * dt;
      if (p.pos.dy > size.y + 30) {
        _pickups.removeAt(i);
        continue;
      }
      if ((p.pos - _pos).distance < pr + p.r + 4) {
        _pickups.removeAt(i);
        p.energy ? _onEnergy(p.pos) : _onCoin(p.pos);
      }
    }

    for (var i = _particles.length - 1; i >= 0; i--) {
      final p = _particles[i];
      p.life -= dt;
      if (p.life <= 0) {
        _particles.removeAt(i);
        continue;
      }
      p.pos += p.vel * dt;
    }
  }

  void _updateCombo(double dt) {
    if (combo.value > 0) {
      _comboT -= dt;
      if (_comboT <= 0) combo.value = 0;
    }
    if (overdrive.value) {
      _overdriveT -= dt;
      energy.value = max(0.0, _overdriveT / 6 * 100);
      if (_overdriveT <= 0) {
        overdrive.value = false;
        energy.value = 0;
      }
    }
  }

  // ----------------------------------------------------------------- events
  void _onCoin(Offset at) {
    combo.value++;
    _maxCombo = max(_maxCombo, combo.value);
    _comboT = 2.2;
    _coins++;
    coinsRun.value = _coins;
    _score += 25 * multiplier;
    score.value = _score;
    _burst(at, const Color(0xFFFFD34D), 8, 120);
    _haptic(light: true);
  }

  void _onEnergy(Offset at) {
    _energyCount++;
    _score += 100 * multiplier;
    score.value = _score;
    _burst(at, const Color(0xFFA24BFF), 14, 170);
    if (!overdrive.value) {
      energy.value = min(100.0, energy.value + 34);
      if (energy.value >= 100) {
        overdrive.value = true; // x2 score + brief invulnerability
        _overdriveT = 6;
        _invuln = max(_invuln, 1.0);
        _burst(_pos, accent, 30, 260);
      }
    }
  }

  void _onHit(Offset at) {
    if (_invuln > 0) {
      _burst(at, const Color(0xFFFF2BD6), 10, 150);
      return;
    }
    hp.value--;
    combo.value = 0;
    _invuln = 1.3;
    _shake = 0.9;
    _burst(_pos, const Color(0xFFFF3B5C), 26, 260);
    _haptic(light: false);
    if (hp.value <= 0) _endRun();
  }

  void _endRun() {
    phase.value = GamePhase.over;
    axis = Offset.zero;
    pauseEngine();
    onRunEnded(RunResult(
      runId: _runId,
      score: _score,
      coins: _coins,
      seconds: _time,
      energyCollected: _energyCount,
      maxCombo: _maxCombo,
    ));
  }

  void _haptic({required bool light}) {
    if (!SaveService.instance.hapticsOn) return;
    light ? HapticFeedback.selectionClick() : HapticFeedback.heavyImpact();
  }

  void _burst(Offset at, Color c, int n, double speed) {
    if (_particles.length > 220) return; // cap for low-end devices
    for (var i = 0; i < n; i++) {
      final ang = _rng.nextDouble() * pi * 2;
      final sp = speed * (0.3 + _rng.nextDouble() * 0.7);
      _particles.add(_Particle(at, Offset(cos(ang), sin(ang)) * sp, 0.4 + _rng.nextDouble() * 0.5, c,
          1.5 + _rng.nextDouble() * 2.5));
    }
  }

  // ----------------------------------------------------------------- render
  @override
  void render(Canvas canvas) {
    final w = size.x, h = size.y;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), _paint..color = const Color(0xFF05030F));
    canvas.save();
    if (_shake > 0) {
      canvas.translate((_rng.nextDouble() - 0.5) * 18 * _shake, (_rng.nextDouble() - 0.5) * 18 * _shake);
    }
    _drawBackground(canvas, w, h);
    for (final p in _pickups) {
      _glow(canvas, p.pos, p.r, p.energy ? const Color(0xFFA24BFF) : const Color(0xFFFFD34D));
    }
    for (final hz in _hazards) {
      final col = hz.kind == 2 ? const Color(0xFFFF3B5C) : const Color(0xFFFF2BD6);
      _glowSquare(canvas, hz.pos, hz.r, col, hz.age);
    }
    for (final p in _particles) {
      final t = p.life / p.maxLife;
      canvas.drawCircle(p.pos, p.size * t + 0.5, _paint..color = _a(p.color, t));
    }
    _drawPlayer(canvas);
    canvas.restore();
  }

  void _drawBackground(Canvas canvas, double w, double h) {
    final line = _paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = _a(const Color(0xFF2D6BFF), 0.22);
    for (var y = _gridScroll - 60; y < h; y += 60) {
      canvas.drawLine(Offset(0, y), Offset(w, y), line);
    }
    for (var x = 0.0; x <= w; x += 60) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), line);
    }
    _paint.style = PaintingStyle.fill;
    for (var i = 0; i < _stars.length; i++) {
      final s = _stars[i];
      final y = (s.dy + _time * (20 + (i % 5) * 12)) % h;
      canvas.drawCircle(Offset(s.dx, y), 1 + (i % 3) * 0.4, _paint..color = _a(const Color(0xFFA24BFF), 0.6));
    }
  }

  void _glow(Canvas c, Offset p, double r, Color col) {
    c.drawCircle(p, r * 2.4, _paint..color = _a(col, 0.10));
    c.drawCircle(p, r * 1.6, _paint..color = _a(col, 0.20));
    c.drawCircle(p, r, _paint..color = col);
  }

  void _glowSquare(Canvas c, Offset p, double r, Color col, double rot) {
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(rot * 1.5);
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 2.7, height: r * 2.7), _paint..color = _a(col, 0.16));
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 1.7, height: r * 1.7), _paint..color = col);
    c.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 0.8, height: r * 0.8),
        _paint..color = const Color(0xFF05030F));
    c.restore();
  }

  void _drawPlayer(Canvas canvas) {
    final col = overdrive.value ? const Color(0xFFFFD34D) : accent;
    for (var i = 0; i < _trail.length; i++) {
      final t = i / _trail.length;
      canvas.drawCircle(_trail[i], _pr * 0.6 * t, _paint..color = _a(col, 0.25 * t));
    }
    // Blink while invulnerable after a hit.
    if (_invuln > 0 && !overdrive.value && (_time * 14).floor().isEven) return;
    final r = _pr;
    canvas.drawCircle(_pos, r * 2.2, _paint..color = _a(col, overdrive.value ? 0.22 : 0.12));
    final path = Path()
      ..moveTo(_pos.dx, _pos.dy - r * 1.25)
      ..lineTo(_pos.dx + r, _pos.dy + r)
      ..lineTo(_pos.dx, _pos.dy + r * 0.45)
      ..lineTo(_pos.dx - r, _pos.dy + r)
      ..close();
    canvas.drawPath(path, _paint..color = col);
    canvas.drawCircle(_pos, r * 0.22, _paint..color = const Color(0xFF05030F));
  }
}
