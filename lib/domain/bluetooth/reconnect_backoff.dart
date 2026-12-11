class ReconnectBackoffScheduler {
  const ReconnectBackoffScheduler._();

  static const List<int> delaysSeconds = <int>[1, 2, 4, 8, 15, 30];

  static Duration delayForAttempt(int attempt) {
    if (attempt <= 0) return Duration(seconds: delaysSeconds.first);
    final idx = (attempt - 1).clamp(0, delaysSeconds.length - 1);
    return Duration(seconds: delaysSeconds[idx]);
  }
}
