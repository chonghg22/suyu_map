import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// 사용자의 실제 위치를 기억한다. 지도 중심과는 관계없다.
class UserLocation {
  Position? _position;
  StreamSubscription<Position>? _subscription;

  /// 위치를 한 번 얻은 뒤 부른다. 이후의 이동도 따라간다.
  void follow(Position position, {Stream<Position>? updates}) {
    _position = position;
    _subscription ??=
        (updates ??
                Geolocator.getPositionStream(
                  locationSettings: const LocationSettings(
                    accuracy: LocationAccuracy.high,
                    distanceFilter: 10,
                  ),
                ))
            .listen(
              (next) => _position = next,
              // 위치 서비스가 꺼지는 등으로 더 알 수 없으면 옛 값을 버린다.
              onError: (_) {
                _position = null;
                dispose();
              },
            );
  }

  /// 사용자 위치에서 해당 좌표까지의 거리(m). 위치를 모르면 null.
  double? distanceTo(double lat, double lng) {
    final position = _position;
    if (position == null) return null;
    return Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      lat,
      lng,
    );
  }

  void dispose() {
    _subscription?.cancel();
    _subscription = null;
  }
}
