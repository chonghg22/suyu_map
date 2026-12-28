import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:mammazone/features/map/nursing_room_sheet.dart';
import 'package:mammazone/features/map/user_location.dart';

Position _at(double lat, double lng) => Position(
  latitude: lat,
  longitude: lng,
  timestamp: DateTime(2026),
  accuracy: 1,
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
  test('위치를 모르면 거리가 없다', () {
    expect(UserLocation().distanceTo(37.5665, 126.9780), isNull);
  });

  test('거리는 사용자 위치에서 재고, 이동하면 따라간다', () async {
    final updates = StreamController<Position>();
    final location = UserLocation()
      ..follow(_at(37.5665, 126.9780), updates: updates.stream);
    addTearDown(location.dispose);

    expect(location.distanceTo(37.5665, 126.9780), 0);
    expect(location.distanceTo(37.5675, 126.9780), closeTo(111, 2));

    updates.add(_at(37.5675, 126.9780));
    await Future<void>.delayed(Duration.zero);
    expect(location.distanceTo(37.5675, 126.9780), 0);

    updates.addError(const LocationServiceDisabledException());
    await Future<void>.delayed(Duration.zero);
    expect(location.distanceTo(37.5675, 126.9780), isNull);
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
