import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// 사용자의 실제 위치를 기억한다. 지도 중심과는 관계없다.
///
/// 지도가 보이는 동안에만 위치를 받는다. 값이 바뀌면 알린다.
///
/// 시스템의 위치 설정 창이 뜰 수 있는 요청은 [locate]뿐이다. 첫 실행과
/// 내 위치 버튼에서만 부른다. 이동을 따라가는 것과 앱·화면 복귀는 창을
/// 띄우지 않는 Android LocationManager를 쓴다.
class UserLocation extends ChangeNotifier {
  /// 이보다 정확도가 나쁘면 거리를 말하지 않는다.
  static const maxAccuracyM = 200.0;

  /// 지도를 열기 전에 첫 위치를 기다리는 시간.
  static const openingWait = Duration(seconds: 10);

  final Future<Position> Function() _request;
  final Stream<Position> Function() _watch;

  Position? _position;
  StreamSubscription<Position>? _subscription;
  Future<Position?>? _pending;
  bool _enabled = false;
  bool _covered = false;
  bool _hidden = false;
  int _generation = 0;

  UserLocation({
    Future<Position> Function()? request,
    Stream<Position> Function()? watch,
  }) : _request = request ?? _currentPosition,
       _watch = watch ?? _quietPositionStream;

  static Future<Position> _currentPosition() =>
      Geolocator.getCurrentPosition(desiredAccuracy: LocationAccuracy.high);

  static Stream<Position> _quietPositionStream() =>
      Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          forceLocationManager: true,
          accuracy: LocationAccuracy.high,
          distanceFilter: 10,
        ),
      );

  bool get _paused => _covered || _hidden;

  /// 권한을 받은 뒤 첫 실행과 내 위치 버튼에서 부른다. 지금 위치를 돌려주고
  /// 이후의 이동도 따라간다. 받지 못하면 null.
  ///
  /// 끝나지 않은 요청이 있으면 그것을 함께 기다린다.
  Future<Position?> locate() =>
      _pending ??= _locate().whenComplete(() => _pending = null);

  Future<Position?> _locate() async {
    _enabled = true;
    final generation = _generation;
    try {
      final position = await _request();
      // 그사이 앱이 뒤로 갔다면 옛 위치이므로 저장하지 않는다.
      if (generation == _generation) _update(position);
      // 함께 요청하면 창이 겹칠 수 있어 첫 요청이 끝난 뒤에 따라간다.
      _subscribe();
      return position;
    } on LocationServiceDisabledException {
      // 창에서 거절했거나 위치가 꺼져 있다.
      _stop();
    } on PermissionDeniedException {
      _stop();
    } catch (_) {
      _subscribe();
    }
    return null;
  }

  /// 내 위치 버튼을 다시 누를 때까지 위치를 받지 않는다.
  void _stop() {
    if (_disposed) return;
    _enabled = false;
    _unsubscribe();
    _position = null;
    notifyListeners();
  }

  /// 지도 위에 다른 화면이 떠 있는 동안 true.
  set covered(bool value) {
    if (_covered == value) return;
    _covered = value;
    _apply();
  }

  /// 앱이 화면에서 사라진 동안 true. 돌아오면 옛 위치 없이 다시 따라간다.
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
    } else {
      _subscribe();
    }
  }

  void _subscribe() {
    if (!_enabled || _paused || _disposed) return;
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

/// 지도를 열 위치를 [wait]까지만 기다린다. 늦게 온 위치는 사용자가 지도를
/// 옮기지 않았을 때만 [onLate]로 알린다.
Future<Position?> openingPosition(
  Future<Position?> request, {
  Duration wait = UserLocation.openingWait,
  required bool Function() mapMoved,
  required void Function(Position position) onLate,
}) {
  return request.timeout(
    wait,
    onTimeout: () {
      request.then((position) {
        if (position != null && !mapMoved()) onLate(position);
      });
      return null;
    },
  );
}
