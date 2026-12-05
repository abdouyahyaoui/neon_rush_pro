import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'run_result.dart';

/// Local persistence + coin economy. Every balance change is a logged
/// transaction with a unique id, so a reward can never be granted twice and
/// the balance can never go negative. The same ids will be used for cloud sync.
class SaveService {
  SaveService._();
  static final SaveService instance = SaveService._();

  late SharedPreferences _p;
  int coins = 0;
  int bestScore = 0;
  int totalRuns = 0;
  bool sfxOn = true;
  bool hapticsOn = true;
  final List<Map<String, dynamic>> _tx = [];
  final Set<String> _ids = {};

  List<Map<String, dynamic>> get transactions => List.unmodifiable(_tx);

  Future<void> load() async {
    _p = await SharedPreferences.getInstance();
    coins = _p.getInt('coins') ?? 0;
    bestScore = _p.getInt('best') ?? 0;
    totalRuns = _p.getInt('runs') ?? 0;
    sfxOn = _p.getBool('sfx') ?? true;
    hapticsOn = _p.getBool('haptics') ?? true;
    _tx.clear();
    _ids.clear();
    final raw = _p.getString('tx');
    if (raw != null) {
      for (final e in (jsonDecode(raw) as List)) {
        final m = Map<String, dynamic>.from(e as Map);
        _tx.add(m);
        _ids.add(m['id'] as String);
      }
    }
    if (coins < 0) coins = 0; // never trust a corrupted negative value
  }

  Future<void> _persist() async {
    await _p.setInt('coins', coins);
    await _p.setInt('best', bestScore);
    await _p.setInt('runs', totalRuns);
    await _p.setBool('sfx', sfxOn);
    await _p.setBool('haptics', hapticsOn);
    if (_tx.length > 300) _tx.removeRange(0, _tx.length - 300);
    await _p.setString('tx', jsonEncode(_tx));
  }

  /// Returns false if [id] was already applied (anti-duplication).
  Future<bool> earn(int amount, String reason, {required String id}) async {
    if (amount <= 0 || _ids.contains(id)) return false;
    coins += amount;
    _log(id, amount, reason);
    await _persist();
    return true;
  }

  /// Returns false on insufficient funds or duplicate id.
  Future<bool> spend(int amount, String reason, {required String id}) async {
    if (amount <= 0 || amount > coins || _ids.contains(id)) return false;
    coins -= amount;
    _log(id, -amount, reason);
    await _persist();
    return true;
  }

  void _log(String id, int delta, String reason) {
    _ids.add(id);
    _tx.add({'id': id, 'delta': delta, 'reason': reason, 'ts': DateTime.now().toUtc().toIso8601String()});
  }

  /// Banks a finished run. Returns true if it is a new personal best.
  /// A lower score never overwrites the best.
  Future<bool> recordRun(RunResult r) async {
    totalRuns++;
    final isBest = r.score > bestScore;
    if (isBest) bestScore = r.score;
    if (r.coins > 0) {
      await earn(r.coins, 'run', id: 'run:${r.runId}');
    } else {
      await _persist();
    }
    return isBest;
  }

  Future<void> setSfx(bool v) async {
    sfxOn = v;
    await _persist();
  }

  Future<void> setHaptics(bool v) async {
    hapticsOn = v;
    await _persist();
  }
}
