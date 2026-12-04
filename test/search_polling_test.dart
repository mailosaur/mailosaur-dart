import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mailosaur/mailosaur.dart';
import 'package:mailosaur/operations/messages.dart';
import 'package:test/test.dart';

const server = 'abcd1234';
final criteria = SearchCriteria(sentTo: 'someone@abcd1234.mailosaur.net');

class FakeSearchApi {
  final String? delayHeader;
  final int? matchOnPoll;
  final List<int> pollTimes = [];
  final Stopwatch _clock = Stopwatch()..start();
  late final Messages messages = Messages(MockClient(_respond), 'https://mailosaur.com/');

  FakeSearchApi({this.delayHeader, this.matchOnPoll});

  List<int> get waits => [for (var i = 1; i < pollTimes.length; i++) pollTimes[i] - pollTimes[i - 1]];

  Future<http.Response> _respond(http.Request request) async {
    pollTimes.add(_clock.elapsedMilliseconds);
    final items = pollTimes.length == matchOnPoll ? [{'id': 'message-id'}] : [];
    return http.Response(
      jsonEncode({'items': items}),
      200,
      headers: {if (delayHeader != null) 'x-ms-delay': delayHeader!},
    );
  }
}

Matcher roughly(int ms) => inInclusiveRange(ms - 5, ms + 100);

void main() {
  group('Search polling', () {
    test('waits 1000 ms between polls when there is no x-ms-delay header', () async {
      final api = FakeSearchApi(matchOnPoll: 2);

      final result = await api.messages.search(server, criteria, timeout: 10000);

      expect(result.items, hasLength(1));
      expect(api.waits, [roughly(1000)]);
    });

    test('follows the x-ms-delay list and repeats its last value', () async {
      final api = FakeSearchApi(delayHeader: '100,250,500', matchOnPoll: 5);

      final result = await api.messages.search(server, criteria, timeout: 10000);

      expect(result.items, hasLength(1));
      expect(api.waits, [roughly(100), roughly(250), roughly(500), roughly(500)]);
    });

    test('stops polling before the next wait would pass the timeout', () async {
      final api = FakeSearchApi(delayHeader: '400');
      final stopwatch = Stopwatch()..start();

      await expectLater(
        api.messages.search(server, criteria, timeout: 1000),
        throwsA(isA<MailosaurError>()),
      );

      expect(stopwatch.elapsedMilliseconds, lessThan(1000));
      expect(api.pollTimes, hasLength(3));
    });

    test('returns an empty result on timeout when errorOnTimeout is false', () async {
      final api = FakeSearchApi(delayHeader: '200');
      final stopwatch = Stopwatch()..start();

      final result = await api.messages.search(server, criteria, timeout: 500, errorOnTimeout: false);

      expect(result.items, isEmpty);
      expect(stopwatch.elapsedMilliseconds, lessThan(500));
    });
  });
}
