class RunResult {
  const RunResult({
    required this.runId,
    required this.score,
    required this.coins,
    required this.seconds,
    required this.energyCollected,
    required this.maxCombo,
  });
  final String runId;
  final int score;
  final int coins;
  final double seconds;
  final int energyCollected;
  final int maxCombo;
}
