import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// 사용자의 실제 위치를 기억한다. 지도 중심과는 관계없다.
///
/// 지도가 보이는 동안에만 위치를 받는다. 값이 바뀌면 알린다.
class UserLocation extends ChangeNotifier {
  /// 이보다 정확도가 나쁘면 거리를 말하지 않는다.
  static const maxAccuracyM = 200.0;

  /// 위치를 한 번 요청할 때 기다리는 시간.
  static const timeLimit = Duration(seconds: 10);

  final Future<Position> Function() _fetch;
  final Stream<Position> Function() _watch;

  Position? _position;
  StreamSubscription<Position>? _subscription;
  bool _enabled = false;
  bool _covered = false;
  bool _hidden = false;
  int _generation = 0;

  UserLocation({
    Future<Position> Function()? fetch,
    Stream<Position> Function()? watch,
  }) : _fetch = fetch ?? _currentPosition,
       _watch = watch ?? _positionStream;

  static Future<Position> _currentPosition() => Geolocator.getCurrentPosition(
    desiredAccuracy: LocationAccuracy.high,
    timeLimit: timeLimit,
  );

  static Stream<Position> _positionStream() => Geolocator.getPositionStream(
    locationSettings: const LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    ),
  );

  bool get _paused => _covered || _hidden;

  /// 권한을 받은 뒤 부른다. 지금 위치를 돌려주고 이후의 이동도 따라간다.
  /// 시간 안에 받지 못하면 null.
  Future<Position?> locate() async {
    _enabled = true;
    final generation = _generation;
    try {
      final position = await _fetch();
      // 그사이 앱이 뒤로 갔다면 옛 위치이므로 저장하지 않는다.
      if (generation == _generation) _update(position);
      return position;
    } catch (_) {
      return null;
    } finally {
      // 첫 요청이 끝난 뒤에 따라간다. 함께 요청하면 시스템의 위치 설정
      // 대화상자가 두 번 뜰 수 있다.
      if (generation == _generation) _subscribe();
    }
  }

  /// 지도 위에 다른 화면이 떠 있는 동안 true.
  set covered(bool value) {
    if (_covered == value) return;
    _covered = value;
    _apply();
  }

  /// 앱이 화면에서 사라진 동안 true. 돌아오면 위치를 새로 받는다.
  set hidden(bool value) {
    if (_hidden == value) return;
    _hidden = value;
    if (value) {
      _generation++;
      _position = null;
      notifyListeners();
    }
    _apply();
  }

  void _apply() {
    if (_paused) {
      _unsubscribe();
    } else if (_enabled) {
      locate();
    }
  }

  void _subscribe() {
    if (_paused || _disposed) return;
    _subscription ??= _watch().listen(
      _update,
      // 위치 서비스가 꺼지는 등으로 더 알 수 없으면 옛 값을 버린다.
      onError: (_) {
        _unsubscribe();
        _position = null;
        notifyListeners();
      },
    );
  }

  void _unsubscribe() {
    _subscription?.cancel();
    _subscription = null;
  }

  void _update(Position position) {
    if (_paused || _disposed) return;
    _position = position;
    notifyListeners();
  }

  /// 사용자 위치에서 해당 좌표까지의 거리(m).
  /// 위치를 모르거나 정확도가 나쁘면 null.
  double? distanceTo(double lat, double lng) {
    final position = _position;
    if (position == null || position.accuracy > maxAccuracyM) return null;
    return Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      lat,
      lng,
    );
  }

  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _unsubscribe();
    super.dispose();
  }
}
