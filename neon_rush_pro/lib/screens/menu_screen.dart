import 'package:flutter/material.dart';
import '../core/theme.dart';
import '../data/save_service.dart';
import 'game_screen.dart';

class MenuScreen extends StatefulWidget {
  const MenuScreen({super.key});
  @override
  State<MenuScreen> createState() => _MenuScreenState();
}

class _MenuScreenState extends State<MenuScreen> {
  final s = SaveService.instance;

  Future<void> _play() async {
    await Navigator.of(context).push(PageRouteBuilder(
      pageBuilder: (_, __, ___) => const GameScreen(),
      transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
    ));
    if (mounted) setState(() {}); // refresh coins / best after a run
  }

  void _settings() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Neon.panel,
      builder: (_) => StatefulBuilder(builder: (ctx, setSheet) {
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text('SETTINGS', style: Neon.title(20)),
            SwitchListTile(
              title: const Text('Haptic feedback'),
              value: s.hapticsOn,
              onChanged: (v) async {
                await s.setHaptics(v);
                setSheet(() {});
              },
            ),
          ]),
        );
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF12082E), Neon.bg]),
        ),
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                _chip(Icons.monetization_on, '${s.coins}', Neon.gold),
                _chip(Icons.emoji_events, '${s.bestScore}', Neon.magenta),
              ]),
            ),
            const Spacer(flex: 2),
            Text('NEON', style: Neon.title(52)),
            Text('RUSH PRO', style: Neon.title(34, color: Neon.magenta)),
            const SizedBox(height: 10),
            const Text('DODGE  •  COLLECT  •  SURVIVE',
                style: TextStyle(color: Colors.white54, letterSpacing: 3, fontSize: 11)),
            const Spacer(),
            NeonButton('PLAY', onTap: _play),
            const SizedBox(height: 16),
            NeonButton('SETTINGS', onTap: _settings, color: Neon.purple),
            const Spacer(flex: 2),
            Text('Runs played: ${s.totalRuns}', style: const TextStyle(color: Colors.white38)),
            const SizedBox(height: 16),
          ]),
        ),
      ),
    );
  }

  Widget _chip(IconData icon, String text, Color c) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c),
          color: c.withAlpha(25),
        ),
        child: Row(children: [
          Icon(icon, color: c, size: 18),
          const SizedBox(width: 6),
          Text(text, style: TextStyle(color: c, fontWeight: FontWeight.bold)),
        ]),
      );
}
