final _digits = RegExp(r'^[0-9]+$');

int pollDelay(String? header, int pollCount) {
  final delays = (header ?? '').split(',').map((entry) => entry.trim()).map((entry) => _digits.hasMatch(entry) ? int.tryParse(entry) ?? 1000 : 1000).toList();
  return pollCount < delays.length ? delays[pollCount] : delays.last;
}

final _stopwatch = Stopwatch()..start();

class PollClock {
  Duration now() => _stopwatch.elapsed;

  Future<void> sleep(Duration duration) => Future.delayed(duration);
}

PollClock pollClock = PollClock();
