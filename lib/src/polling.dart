int pollDelay(String? header, int pollCount) {
  final delays = (header ?? '').split(',').map((entry) => int.tryParse(entry.trim()) ?? 1000).toList();
  return pollCount < delays.length ? delays[pollCount] : delays.last;
}

final _stopwatch = Stopwatch()..start();

class PollClock {
  int now() => _stopwatch.elapsedMilliseconds;

  Future<void> sleep(int milliseconds) => Future.delayed(Duration(milliseconds: milliseconds));
}

PollClock pollClock = PollClock();
