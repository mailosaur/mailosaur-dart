import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mailosaur/mailosaur.dart';
import 'package:mailosaur/operations/files.dart';
import 'package:mailosaur/operations/messages.dart';
import 'package:mailosaur/src/polling.dart' show PollClock, pollClock;
import 'package:test/test.dart';

class FakePollClock implements PollClock {
  final waits = <int>[];
  var _now = Duration.zero;

  @override
  Duration now() => _now;

  @override
  Future<void> sleep(Duration duration) async {
    waits.add(duration.inMilliseconds);
    _now += duration;
  }
}

const baseUrl = 'https://mailosaur.test/';
const server = 'abcd1234';
const previewBytes = [137, 80, 78, 71];

void main() {
  late FakePollClock clock;
  late int requests;
  final criteria = SearchCriteria(sentTo: 'someone@abcd1234.mailosaur.net');

  setUp(() {
    clock = FakePollClock();
    pollClock = clock;
    requests = 0;
  });

  tearDown(() => pollClock = PollClock());

  MockClient fakeHttp(List<http.Response> responses) => MockClient((_) async {
        requests++;
        if (requests > 20) {
          fail('Polling made more than 20 requests; the timeout check never stopped it');
        }
        return responses[min(requests, responses.length) - 1];
      });

  Map<String, String> delayHeader(String? delay) => delay == null ? {} : {'x-ms-delay': delay};

  http.Response empty([String? delay]) => http.Response(jsonEncode({'items': []}), 200, headers: delayHeader(delay));

  http.Response match([String? delay]) => http.Response(jsonEncode({'items': [{'id': 'match'}]}), 200, headers: delayHeader(delay));

  http.Response pending([String? delay]) => http.Response('', 202, headers: delayHeader(delay));

  http.Response ready([String? delay]) => http.Response.bytes(previewBytes, 200, headers: delayHeader(delay));

  Messages messages(List<http.Response> responses) => Messages(fakeHttp(responses), baseUrl);

  Files files(List<http.Response> responses) => Files(fakeHttp(responses), baseUrl);

  test('search waits 1000 ms when there is no delay header', () async {
    final result = await messages([empty(), match()]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [1000]);
    expect(requests, 2);
    expect(result.items.single.id, 'match');
  });

  test('search waits a sub-second delay as given', () async {
    final result = await messages([empty('500'), match('500')]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [500]);
    expect(requests, 2);
    expect(result.items.single.id, 'match');
  });

  test('search waits a delay over one second as given', () async {
    final result = await messages([empty('1500'), match('1500')]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [1500]);
    expect(requests, 2);
    expect(result.items.single.id, 'match');
  });

  test('search uses each listed delay in turn, then repeats the last', () async {
    const delay = '1000,2000,3000';
    final result = await messages([...List.filled(4, empty(delay)), match(delay)]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [1000, 2000, 3000, 3000]);
    expect(requests, 5);
    expect(result.items.single.id, 'match');
  });

  test('search stops before a wait that would pass the timeout', () async {
    final result = await messages([empty('1000,2000,3000')]).search(server, criteria, timeout: 5000, errorOnTimeout: false);
    expect(clock.waits, [1000, 2000]);
    expect(requests, 3);
    expect(result.items, isEmpty);
  });

  test('search throws a timeout error when nothing matches in time', () async {
    await expectLater(
      messages([empty('1000,2000,3000')]).search(server, criteria, timeout: 5000),
      throwsA(isA<MailosaurError>().having((e) => e.errorType, 'errorType', 'search_timeout')),
    );
    expect(clock.waits, [1000, 2000]);
    expect(requests, 3);
  });

  test('search treats a delay that is not a number as 1000 ms', () async {
    const delay = 'abc,,+500,-500,1500';
    final result = await messages([...List.filled(5, empty(delay)), match(delay)]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [1000, 1000, 1000, 1000, 1500]);
    expect(requests, 6);
    expect(result.items.single.id, 'match');
  });

  test('search still waits when the wait ends exactly at the timeout', () async {
    final result = await messages([empty('1000,2000,3000')]).search(server, criteria, timeout: 6000, errorOnTimeout: false);
    expect(clock.waits, [1000, 2000, 3000]);
    expect(requests, 4);
    expect(result.items, isEmpty);
  });

  test('search measures elapsed time in milliseconds', () async {
    final result = await messages([empty('700,1500')]).search(server, criteria, timeout: 2000, errorOnTimeout: false);
    expect(clock.waits, [700]);
    expect(requests, 2);
    expect(result.items, isEmpty);
  });

  test('search reads the delay from the latest response', () async {
    final result = await messages([empty('500'), empty('1500'), match('1500')]).search(server, criteria, timeout: 60000);
    expect(clock.waits, [500, 1500]);
    expect(requests, 3);
    expect(result.items.single.id, 'match');
  });

  test('preview waits 1000 ms when there is no delay header', () async {
    final bytes = await files([pending(), ready()]).getPreview('preview');
    expect(clock.waits, [1000]);
    expect(requests, 2);
    expect(bytes, previewBytes);
  });

  test('preview waits a sub-second delay as given', () async {
    final bytes = await files([pending('500'), ready('500')]).getPreview('preview');
    expect(clock.waits, [500]);
    expect(requests, 2);
    expect(bytes, previewBytes);
  });

  test('preview waits a delay over one second as given', () async {
    final bytes = await files([pending('1500'), ready('1500')]).getPreview('preview');
    expect(clock.waits, [1500]);
    expect(requests, 2);
    expect(bytes, previewBytes);
  });

  test('preview uses each listed delay in turn, then repeats the last', () async {
    const delay = '1000,2000,3000';
    final bytes = await files([...List.filled(4, pending(delay)), ready(delay)]).getPreview('preview');
    expect(clock.waits, [1000, 2000, 3000, 3000]);
    expect(requests, 5);
    expect(bytes, previewBytes);
  });

  test('preview treats a delay that is not a number as 1000 ms', () async {
    const delay = 'abc,,+500,-500,1500';
    final bytes = await files([...List.filled(5, pending(delay)), ready(delay)]).getPreview('preview');
    expect(clock.waits, [1000, 1000, 1000, 1000, 1500]);
    expect(requests, 6);
    expect(bytes, previewBytes);
  });

  test('preview throws a timeout error when the preview is not ready in time', () async {
    await expectLater(
      files([pending('60000')]).getPreview('preview'),
      throwsA(isA<MailosaurError>().having((e) => e.errorType, 'errorType', 'preview_timeout')),
    );
    expect(clock.waits, [60000, 60000]);
    expect(requests, 3);
  });

  test('preview measures elapsed time in milliseconds', () async {
    await expectLater(
      files([pending('60700,59500')]).getPreview('preview'),
      throwsA(isA<MailosaurError>().having((e) => e.errorType, 'errorType', 'preview_timeout')),
    );
    expect(clock.waits, [60700]);
    expect(requests, 2);
  });

  test('preview reads the delay from the latest response', () async {
    final bytes = await files([pending('500'), pending('1500'), ready('1500')]).getPreview('preview');
    expect(clock.waits, [500, 1500]);
    expect(requests, 3);
    expect(bytes, previewBytes);
  });
}
