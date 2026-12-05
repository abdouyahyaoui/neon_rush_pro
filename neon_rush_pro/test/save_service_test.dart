import 'package:flutter_test/flutter_test.dart';
import 'package:neon_rush_pro/data/run_result.dart';
import 'package:neon_rush_pro/data/save_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await SaveService.instance.load();
  });

  test('earn is idempotent per id', () async {
    final s = SaveService.instance;
    expect(await s.earn(50, 'x', id: 'a'), true);
    expect(await s.earn(50, 'x', id: 'a'), false);
    expect(s.coins, 50);
  });

  test('spend never goes negative', () async {
    final s = SaveService.instance;
    await s.earn(30, 'x', id: 'a');
    expect(await s.spend(31, 'buy', id: 'b'), false);
    expect(await s.spend(30, 'buy', id: 'c'), true);
    expect(s.coins, 0);
  });

  test('lower score does not overwrite best; state survives reload', () async {
    final s = SaveService.instance;
    RunResult r(String id, int score) => RunResult(
        runId: id, score: score, coins: 5, seconds: 20, energyCollected: 0, maxCombo: 1);
    expect(await s.recordRun(r('1', 1000)), true);
    expect(await s.recordRun(r('2', 400)), false);
    await s.load();
    expect(s.bestScore, 1000);
    expect(s.coins, 10);
  });
}
