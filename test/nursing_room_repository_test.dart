import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mammazone/core/geo.dart';
import 'package:mammazone/data/repositories/nursing_room_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

// 서울시청. 시험에서 '사용자 위치'로 쓴다.
const _lat = 37.5665;
const _lng = 126.9780;

Map<String, dynamic> _room(int id, double lat, double lng) => {
  'id': id,
  'name': '수유실 $id',
  'road_address': '시험로 $id',
  'floor_info': '1층',
  'lat': lat,
  'lng': lng,
};

/// PostgREST처럼 답하는 가짜 서버. 받은 요청을 모두 남긴다.
class _Server {
  _Server(this.rooms);

  List<Map<String, dynamic>> rooms;
  List<Map<String, dynamic>> ratings = [];

  /// 서버가 한 번에 주는 행 수 한도.
  int maxRows = 1000;

  /// 이 번호(1부터)의 요청부터 실패한다.
  int? failFrom;

  /// 있으면 이것이 끝날 때까지 답하지 않는다.
  Completer<void>? gate;

  final requests = <http.Request>[];

  late final client = SupabaseClient(
    'http://server.test',
    'test-key',
    httpClient: MockClient(_answer),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  Future<http.Response> _answer(http.Request request) async {
    requests.add(request);
    await gate?.future;
    if (failFrom != null && requests.length >= failFrom!) {
      return http.Response('{"message":"down"}', 500, request: request);
    }
    final query = request.url.queryParameters;
    final table = request.url.pathSegments.last;
    final isRooms = table == 'nursing_room';
    final idColumn = isRooms ? 'id' : 'nursing_room_id';
    // `gt.` 조건이 둘일 수 있다(review_count와 id).
    final after = (request.url.queryParametersAll[idColumn] ?? const [])
        .where((v) => v.startsWith('gt.'))
        .map((v) => int.parse(v.substring(3)))
        .firstOrNull;
    final all = [...(isRooms ? rooms : ratings)]
      ..sort((a, b) => (a[idColumn] as int).compareTo(b[idColumn] as int));
    final rest = all.where(
      (r) => after == null || (r[idColumn] as int) > after,
    );
    final limit = int.parse(query['limit']!);
    final page = rest.take(limit < maxRows ? limit : maxRows).toList();
    return http.Response.bytes(
      utf8.encode(jsonEncode(page)),
      200,
      request: request,
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'content-range': '0-${page.length - 1}/${all.length}',
      },
    );
  }
}

void main() {
  late Directory directory;
  late DateTime now;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('rooms');
    now = DateTime.utc(2027, 1, 2);
  });
  tearDown(() => directory.delete(recursive: true));

  NursingRoomRepository repository(_Server server, {int pageSize = 1000}) =>
      NursingRoomRepository(
        client: () => server.client,
        directory: () async => directory,
        now: () => now,
        pageSize: pageSize,
      );

  File saved() => File('${directory.path}/${NursingRoomRepository.fileName}');

  // id 1~25: 서울시청에서 북쪽으로 10m씩.
  List<Map<String, dynamic>> near(int count) => [
    for (var i = 1; i <= count; i++) _room(i, _lat + i * 0.00009, _lng),
  ];

  List<Object?> ids(List<Map<String, dynamic>> rooms) => [
    for (final room in rooms) room['id'],
  ];

  test('목록을 나눠 받아 빠짐없이 모은다', () async {
    final server = _Server(near(25));
    final found = await repository(server, pageSize: 10).nearby(_lat, _lng);

    expect(ids(found), [for (var i = 1; i <= 25; i++) i]);
    final rooms = server.requests.where(
      (r) => r.url.path.endsWith('/nursing_room'),
    );
    expect(rooms.length, 3);
    expect(
      [for (final r in rooms) r.url.queryParameters['id']],
      [null, 'gt.10', 'gt.20'],
    );
    for (final r in rooms) {
      expect(r.url.queryParameters['order'], 'id.asc.nullslast');
    }
  });

  test('서버의 행 수 한도가 요청보다 작아도 빠진 행이 없다', () async {
    final server = _Server(near(25))..maxRows = 7;
    final found = await repository(server).nearby(_lat, _lng);
    expect(found.length, 25);
  });

  test('평점은 리뷰가 있는 곳에만 붙는다', () async {
    final server = _Server(near(2))
      ..ratings = [
        {'nursing_room_id': 2, 'avg_total': 4.5, 'review_count': 3},
      ];
    final found = await repository(server).nearby(_lat, _lng);
    expect(found[0]['review_count'], isNull);
    expect(found[1]['avg_total'], 4.5);
    expect(found[1]['review_count'], 3);
  });

  test('처음 받기에 실패하면 예외를 던지고, 다음에 다시 받는다', () async {
    final server = _Server(near(3))..failFrom = 1;
    final repo = repository(server);
    await expectLater(repo.nearby(_lat, _lng), throwsA(anything));
    expect(saved().existsSync(), isFalse);

    server.failFrom = null;
    expect((await repo.nearby(_lat, _lng)).length, 3);
  });

  test('동시에 여러 번 불러도 한 번만 받는다', () async {
    final server = _Server(near(3));
    final repo = repository(server);
    await Future.wait([repo.nearby(_lat, _lng), repo.nearby(_lat, _lng)]);
    // 목록 한 쪽과 평점 한 번.
    expect(server.requests.length, 2);
  });

  test('저장본이 있으면 서버에 묻지 않고 쓴다', () async {
    await repository(_Server(near(3))).nearby(_lat, _lng);

    now = now.add(const Duration(days: 6));
    final server = _Server(near(3))..failFrom = 1;
    final found = await repository(server).nearby(_lat, _lng);

    expect(ids(found), [1, 2, 3]);
    expect(found.first['name'], '수유실 1');
    expect(server.requests, isEmpty);
  });

  test('오래된 저장본은 먼저 보여 주고 뒤에서 새로 받는다', () async {
    await repository(_Server(near(3))).nearby(_lat, _lng);

    now = now.add(const Duration(days: 7));
    final server = _Server(near(5))..gate = Completer<void>();
    final repo = repository(server);
    // 서버가 아직 답하지 않았는데도 저장본이 나온다.
    expect((await repo.nearby(_lat, _lng)).length, 3);

    server.gate!.complete();
    await repo.refreshing;
    expect((await repo.nearby(_lat, _lng)).length, 5);
    expect((await repository(_Server([])).nearby(_lat, _lng)).length, 5);
  });

  test('중간에 실패하면 이전 저장본을 그대로 쓴다', () async {
    await repository(_Server(near(3))).nearby(_lat, _lng);
    final before = saved().readAsStringSync();

    now = now.add(const Duration(days: 8));
    // 첫 쪽은 받고 둘째 쪽에서 실패한다.
    final server = _Server(near(25))..failFrom = 2;
    final repo = repository(server, pageSize: 10);
    expect((await repo.nearby(_lat, _lng)).length, 3);
    await repo.refreshing;

    expect(server.requests.length, 2);
    expect((await repo.nearby(_lat, _lng)).length, 3);
    expect(saved().readAsStringSync(), before);

    // 바로 다시 시도하지 않고, 한 시간 뒤에 다시 받는다.
    expect(server.requests.length, 2);
    server.failFrom = null;
    now = now.add(NursingRoomRepository.retryAfter);
    await repo.nearby(_lat, _lng);
    await repo.refreshing;
    expect((await repo.nearby(_lat, _lng)).length, 25);
  });

  test('서버가 빈 목록을 주면 저장본을 바꾸지 않는다', () async {
    await repository(_Server(near(3))).nearby(_lat, _lng);
    now = now.add(const Duration(days: 8));
    final repo = repository(_Server([]));
    await repo.nearby(_lat, _lng);
    await repo.refreshing;
    expect((await repo.nearby(_lat, _lng)).length, 3);
  });

  for (final (label, content) in [
    ('글이 잘린', '{"version":1,"saved_at":"2027-01-02T00:00:00Z","rooms":[{'),
    ('JSON이 아닌', 'garbage'),
    ('모양이 다른', '[1,2,3]'),
    ('판이 다른', '{"version":999,"saved_at":"2027-01-02T00:00:00Z","rooms":[]}'),
    (
      '값의 형식이 다른',
      '{"version":1,"saved_at":"2027-01-02T00:00:00Z",'
          '"rooms":[{"id":1,"name":2,"lat":"x","lng":1}]}',
    ),
  ]) {
    test('$label 저장본은 버리고 다시 받는다', () async {
      saved().writeAsStringSync(content);
      final server = _Server(near(3));
      expect((await repository(server).nearby(_lat, _lng)).length, 3);
      expect(server.requests, isNotEmpty);
      expect(jsonDecode(saved().readAsStringSync())['rooms'], hasLength(3));
    });
  }

  test('저장하지 못해도 받은 목록을 보여 준다', () async {
    final repo = NursingRoomRepository(
      client: () => _Server(near(3)).client,
      directory: () async => throw const FileSystemException('no storage'),
    );
    expect((await repo.nearby(_lat, _lng)).length, 3);
  });

  test('나가는 요청에 좌표나 지역 조건이 없다', () async {
    final server = _Server(near(25));
    final repo = repository(server, pageSize: 10);
    await repo.nearby(_lat, _lng);
    await repo.nearby(35.1151, 129.0414);
    now = now.add(const Duration(days: 8));
    await repo.nearby(33.4996, 126.5312);
    await repo.refreshing;

    expect(server.requests, isNotEmpty);
    for (final request in server.requests) {
      expect(request.method, 'GET');
      expect(request.body, isEmpty);
      expect(request.url.path, isNot(contains('rpc')));
      final filters = request.url.queryParameters.keys.toSet()
        ..removeAll(['select', 'order', 'limit', 'offset']);
      expect(
        filters.difference({'status', 'id', 'review_count', 'nursing_room_id'}),
        isEmpty,
        reason: '${request.url}',
      );
      final sent = '${request.url} ${request.headers}';
      for (final part in ['37.5', '126.9', '35.1', '129.0', '33.4', '126.5']) {
        expect(sent, isNot(contains(part)));
      }
    }
  });

  group('주변 찾기', () {
    test('반경 경계 안쪽만, 가까운 순으로 고른다', () {
      // 위도 37.5665에서 북쪽 2,000m는 약 0.018020도다.
      final inside = _room(1, _lat + 0.018018, _lng);
      final outside = _room(2, _lat + 0.018022, _lng);
      expect(geodesicDistance(_lat, _lng, inside['lat'], _lng), lessThan(2000));
      expect(
        geodesicDistance(_lat, _lng, outside['lat'], _lng),
        greaterThan(2000),
      );
      // 동서 방향도 걸러지지 않아야 한다.
      final east = _room(3, _lat, _lng + 0.0226);
      expect(geodesicDistance(_lat, _lng, _lat, east['lng']), lessThan(2000));

      final found = nearbyRooms([outside, east, inside], _lat, _lng, 2000);
      expect(ids(found), [3, 1]);
    });

    test('거리가 같으면 id 순이고 좌표가 없는 행은 뺀다', () {
      final rooms = [
        _room(9, _lat, _lng),
        _room(4, _lat, _lng),
        {..._room(5, _lat, _lng), 'lat': null},
      ];
      expect(ids(nearbyRooms(rooms, _lat, _lng, 2000)), [4, 9]);
    });

    test('거리가 타원체 기준이다', () {
      // Vincenty 논문의 시험값: Flinders Peak – Buninyong 54,972.271m.
      expect(
        geodesicDistance(
          -37.95103341666667,
          144.42486788888888,
          -37.65282113888889,
          143.92649552777777,
        ),
        closeTo(54972.271, 0.01),
      );
      expect(geodesicDistance(_lat, _lng, _lat, _lng), 0);
    });

    test('4천 곳에서 고르는 것이 화면을 끊지 않는다', () {
      final rooms = [
        // 실제에서 가장 붐비는 곳(약 85곳)보다 많게 주변에 두고,
        for (var i = 0; i < 200; i++)
          _room(i, _lat + (i % 20) * 0.0008, _lng + (i % 10) * 0.0015),
        // 나머지는 전국에 흩어 놓는다.
        for (var i = 200; i < 4100; i++)
          _room(i, 33.2 + (i % 53) * 0.1, 126.2 + (i % 31) * 0.1),
      ];
      final watch = Stopwatch()..start();
      for (var i = 0; i < 20; i++) {
        nearbyRooms(rooms, _lat, _lng, 2000);
      }
      // 화면 한 장(16ms)보다 짧아야 한다. 시험 장비가 느려도 통과하게 여유를 둔다.
      expect(watch.elapsedMilliseconds / 20, lessThan(16));
    });
  });
}
