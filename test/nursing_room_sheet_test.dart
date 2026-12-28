import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mammazone/features/map/nursing_room_sheet.dart';
import 'package:mammazone/features/map/user_location.dart';

Position _at(double lat, double lng, {double accuracy = 1}) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026),
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Future<void> _pump(
  WidgetTester tester, {
  required double? distanceM,
  int reviewCount = 0,
}) {
  return tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: NursingRoomSheet(
          name: '수유실',
          address: '주소',
          floorInfo: '',
          distanceM: distanceM,
          avgTotal: 4.5,
          reviewCount: reviewCount,
          onDetail: () {},
        ),
      ),
    ),
  );
}

void main() {
  late StreamController<Position> updates;
  late Position next;
  late int fetches;

  setUp(() {
    updates = StreamController<Position>.broadcast();
    next = _at(37.5665, 126.9780);
    fetches = 0;
  });

  UserLocation create({Future<Position> Function()? fetch}) {
    final location = UserLocation(
      fetch:
          fetch ??
          () async {
            fetches++;
            return next;
          },
      watch: () => updates.stream,
    );
    addTearDown(location.dispose);
    return location;
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);
  // 처음 위치에서 북쪽으로 약 111m.
  double? near(UserLocation location) => location.distanceTo(37.5675, 126.9780);

  test('위치를 모르면 거리가 없다', () {
    expect(create().distanceTo(37.5665, 126.9780), isNull);
  });

  test('거리는 사용자 위치에서 재고, 이동하면 따라간다', () async {
    final location = create();
    await location.locate();
    expect(near(location), closeTo(111, 2));

    updates.add(_at(37.5675, 126.9780));
    await settle();
    expect(near(location), 0);

    updates.addError(const LocationServiceDisabledException());
    await settle();
    expect(near(location), isNull);
  });

  test('정확도가 200m보다 나쁘면 거리가 없다', () async {
    next = _at(37.5665, 126.9780, accuracy: 2000);
    final location = create();
    await location.locate();
    expect(near(location), isNull);

    updates.add(_at(37.5665, 126.9780, accuracy: 200));
    await settle();
    expect(near(location), isNotNull);
  });

  test('시간 안에 못 받으면 null이고, 나중에 오는 위치는 쓴다', () async {
    final location = create(
      fetch: () async => throw TimeoutException('', UserLocation.timeLimit),
    );
    expect(await location.locate(), isNull);

    updates.add(_at(37.5675, 126.9780));
    await settle();
    expect(near(location), 0);
  });

  test('첫 요청이 끝나기 전에는 이동 알림을 받지 않는다', () async {
    final pending = Completer<Position>();
    final location = create(fetch: () => pending.future);
    final first = location.locate();
    expect(updates.hasListener, isFalse);

    pending.complete(next);
    await first;
    expect(updates.hasListener, isTrue);
  });

  test('앱이 다시 앞으로 오면 옛 위치를 버리고 새로 받는다', () async {
    final location = create();
    await location.locate();

    location.hidden = true;
    expect(near(location), isNull);
    expect(updates.hasListener, isFalse);

    // 가만히 있어 이동 알림이 없어도 새로 받은 위치로 거리가 돌아온다.
    location.hidden = false;
    expect(near(location), isNull);
    await settle();
    expect(near(location), closeTo(111, 2));
    expect(fetches, 2);
  });

  test('뒤로 가기 전에 요청한 위치는 늦게 와도 쓰지 않는다', () async {
    final requests = <Completer<Position>>[];
    final location = create(
      fetch: () {
        requests.add(Completer<Position>());
        return requests.last.future;
      },
    );
    final first = location.locate();
    location.hidden = true;
    location.hidden = false;

    requests.first.complete(_at(37.5665, 126.9780));
    await first;
    expect(near(location), isNull);

    requests.last.complete(_at(37.5675, 126.9780));
    await settle();
    expect(near(location), 0);
  });

  test('위에 다른 화면이 있는 동안에는 위치를 받지 않는다', () async {
    final location = create();
    await location.locate();

    location.covered = true;
    expect(updates.hasListener, isFalse);
    // 그 상태에서 앱을 뒤로 보냈다 와도 받지 않는다.
    location.hidden = true;
    location.hidden = false;
    expect(updates.hasListener, isFalse);
    expect(fetches, 1);

    location.covered = false;
    await settle();
    expect(updates.hasListener, isTrue);
    expect(fetches, 2);
  });

  testWidgets('마커를 누르면 사용자 위치에서 잰 거리가 보이고, 위치에 따라 바뀐다', (tester) async {
    final location = create();
    await location.locate();
    final room = <String, dynamic>{
      'id': 1,
      'name': '수유실',
      'lat': 37.5675,
      'lng': 126.9780,
      // 지도 중심에서 잰 값은 쓰지 않는다.
      'distance_m': 999,
    };

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NursingRoomSheet.forRoom(
            room: room,
            userLocation: location,
            onDetail: () {},
          ),
        ),
      ),
    );
    expect(find.text('111m'), findsOneWidget);
    expect(find.text('999m'), findsNothing);

    location.hidden = true;
    await tester.pump();
    expect(find.byIcon(Icons.directions_walk), findsNothing);
  });

  testWidgets('거리를 알면 보인다', (tester) async {
    await _pump(tester, distanceM: 199.4);
    expect(find.text('199m'), findsOneWidget);
    expect(find.byIcon(Icons.directions_walk), findsOneWidget);
  });

  testWidgets('1km 이상은 km로 보인다', (tester) async {
    await _pump(tester, distanceM: 1530);
    expect(find.text('1.5km'), findsOneWidget);
  });

  testWidgets('거리를 모르면 숨기고 평점은 남는다', (tester) async {
    await _pump(tester, distanceM: null, reviewCount: 3);
    expect(find.byIcon(Icons.directions_walk), findsNothing);
    expect(find.text('4.5 (3)'), findsOneWidget);
  });
}
