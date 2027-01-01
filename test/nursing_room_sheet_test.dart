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

class _FakeGeolocator extends GeolocatorPlatform {
  LocationSettings? settings;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => _at(37.5665, 126.9780);

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    settings = locationSettings;
    return const Stream.empty();
  }
}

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
  late int requests;

  setUp(() {
    updates = StreamController<Position>.broadcast();
    next = _at(37.5665, 126.9780);
    requests = 0;
  });

  UserLocation create({Future<Position> Function()? request}) {
    final location = UserLocation(
      request:
          request ??
          () async {
            requests++;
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

  test('위치를 못 받았어도 나중에 오는 이동 알림은 쓴다', () async {
    final location = create(request: () async => throw TimeoutException('gps'));
    expect(await location.locate(), isNull);

    updates.add(_at(37.5675, 126.9780));
    await settle();
    expect(near(location), 0);
  });

  test('첫 요청이 끝나기 전에는 이동 알림을 받지 않는다', () async {
    final pending = Completer<Position>();
    final location = create(request: () => pending.future);
    final first = location.locate();
    expect(updates.hasListener, isFalse);

    pending.complete(next);
    await first;
    expect(updates.hasListener, isTrue);
  });

  test('앱이나 화면에서 돌아와도 창이 뜰 수 있는 요청은 하지 않는다', () async {
    final location = create();
    await location.locate();

    location.hidden = true;
    expect(near(location), isNull);
    expect(updates.hasListener, isFalse);
    location.hidden = false;
    // 옛 위치는 쓰지 않고, 새 알림이 오면 거리가 돌아온다.
    expect(near(location), isNull);
    updates.add(next);
    await settle();
    expect(near(location), closeTo(111, 2));

    location.covered = true;
    expect(updates.hasListener, isFalse);
    // 그 상태에서 앱을 뒤로 보냈다 와도 받지 않는다.
    location.hidden = true;
    location.hidden = false;
    expect(updates.hasListener, isFalse);
    location.covered = false;
    expect(updates.hasListener, isTrue);
    expect(requests, 1);
  });

  for (final refusal in <Object>[
    const LocationServiceDisabledException(),
    const PermissionDeniedException('denied'),
  ]) {
    test('거절하면($refusal) 버튼을 누르기 전까지 다시 받지 않는다', () async {
      var asked = 0;
      final location = create(
        request: () async {
          if (++asked == 1) throw refusal;
          return next;
        },
      );
      expect(await location.locate(), isNull);
      expect(updates.hasListener, isFalse);

      location.hidden = true;
      location.hidden = false;
      location.covered = true;
      location.covered = false;
      await settle();
      expect(asked, 1);
      expect(updates.hasListener, isFalse);

      // 내 위치 버튼.
      expect(await location.locate(), next);
      expect(asked, 2);
      expect(updates.hasListener, isTrue);
    });
  }

  test('요청이 끝나기 전에 또 불러도 창은 한 번만 뜬다', () async {
    final pending = Completer<Position>();
    var asked = 0;
    final location = create(
      request: () {
        asked++;
        return pending.future;
      },
    );
    final first = location.locate();
    final second = location.locate();
    pending.complete(next);

    expect(await first, next);
    expect(await second, next);
    expect(asked, 1);
  });

  test('뒤로 가기 전에 요청한 위치는 늦게 와도 쓰지 않는다', () async {
    final pending = Completer<Position>();
    final location = create(request: () => pending.future);
    final first = location.locate();
    location.hidden = true;
    location.hidden = false;

    pending.complete(next);
    await first;
    expect(near(location), isNull);
  });

  test('돌아왔을 때 위치를 쓸 수 없으면 옛 거리를 숨긴다', () async {
    final location = create();
    await location.locate();
    location.covered = true;
    location.covered = false;

    updates.addError(const LocationServiceDisabledException());
    await settle();
    expect(near(location), isNull);
  });

  for (final moved in [false, true]) {
    testWidgets('높이가 낮아도 넘치지 않고 상세보기를 누를 수 있다', (tester) async {
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              height: 150,
              child: NursingRoomSheet(
                name: '수유실',
                address: '주소',
                floorInfo: '',
                distanceM: 150,
                avgTotal: 4.5,
                reviewCount: 1,
                onDetail: () => tapped = true,
              ),
            ),
          ),
        ),
      ),
    );

    await tester.ensureVisible(find.text('상세보기'));
    await tester.tap(find.text('상세보기'));

    expect(tapped, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('늦게 온 위치: 거리에는 쓰고, 지도를 ${moved ? '옮겼으면 두고' : '안 옮겼으면 옮긴'}다', (
      tester,
    ) async {
      final pending = Completer<Position>();
      final location = create(request: () => pending.future);
      final late = <Position>[];
      var opened = false;
      Position? first;
      openingPosition(
        location.locate(),
        mapMoved: () => moved,
        onLate: late.add,
      ).then((position) {
        opened = true;
        first = position;
      });

      await tester.pump(const Duration(seconds: 9));
      expect(opened, isFalse);
      await tester.pump(const Duration(seconds: 1));
      expect(opened, isTrue);
      expect(first, isNull);

      pending.complete(next);
      await tester.pump();
      expect(near(location), closeTo(111, 2));
      expect(late, moved ? isEmpty : [next]);
    });
  }

  test('따라가기는 설정 창이 없는 LocationManager를 쓴다', () async {
    final platform = _FakeGeolocator();
    GeolocatorPlatform.instance = platform;
    final location = UserLocation();
    addTearDown(location.dispose);
    await location.locate();

    expect(platform.settings, isA<AndroidSettings>());
    expect(
      (platform.settings! as AndroidSettings).forceLocationManager,
      isTrue,
    );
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
