import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/supabase_constants.dart';
import '../../core/geo.dart';

/// 수유실 목록을 통째로 받아 두고, 주변 검색을 휴대폰 안에서 한다.
///
/// 서버에는 위치 좌표나 지역 조건을 보내지 않는다. 목록 전체를 id 순으로
/// 나눠 받고, 전부 받았을 때만 저장본을 바꾼다.
class NursingRoomRepository {
  NursingRoomRepository({
    SupabaseClient Function()? client,
    Future<Directory> Function()? directory,
    DateTime Function()? now,
    this.pageSize = 1000,
  }) : _client = client ?? (() => Supabase.instance.client),
       _directory = directory ?? getApplicationSupportDirectory,
       _now = now ?? DateTime.now;

  static final instance = NursingRoomRepository();

  /// 저장 형식. 바꾸면 이전 저장본은 버리고 다시 받는다.
  static const formatVersion = 1;
  static const fileName = 'nursing_rooms.json';

  /// 저장본이 이보다 오래되면 뒤에서 새로 받는다.
  static const maxAge = Duration(days: 7);

  /// 새로 받기에 실패한 뒤 다시 시도하기까지의 간격.
  static const retryAfter = Duration(hours: 1);

  final SupabaseClient Function() _client;
  final Future<Directory> Function() _directory;
  final DateTime Function() _now;
  final int pageSize;

  _Snapshot? _snapshot;
  bool _fileRead = false;
  Future<_Snapshot>? _download;
  Future<void>? _refresh;
  DateTime? _lastAttempt;

  /// 뒤에서 새로 받는 중이면 그것이 끝날 때까지 기다린다. 시험에서 쓴다.
  @visibleForTesting
  Future<void> get refreshing => _refresh ?? Future.value();

  /// [lat], [lng]에서 [radiusM] 안의 수유실을 가까운 순으로 돌려준다.
  ///
  /// 저장본이 없으면 받아 온 뒤 돌려주고, 받지 못하면 예외를 던진다.
  Future<List<Map<String, dynamic>>> nearby(
    double lat,
    double lng, {
    double radiusM = 2000,
  }) async {
    final snapshot = await _load();
    return nearbyRooms(snapshot.rooms, lat, lng, radiusM);
  }

  Future<_Snapshot> _load() async {
    if (_snapshot == null && !_fileRead) {
      final saved = await _read();
      _fileRead = true;
      // 읽는 동안 받기가 끝났으면 새 것을 둔다.
      _snapshot ??= saved;
    }
    final snapshot = _snapshot;
    if (snapshot == null) return _fetch();
    _refreshIfOld(snapshot);
    return snapshot;
  }

  void _refreshIfOld(_Snapshot snapshot) {
    final now = _now();
    final age = now.difference(snapshot.savedAt);
    // 저장 시각이 미래면 휴대폰 시계가 바뀐 것이므로 다시 받는다.
    if (age < maxAge && !age.isNegative) return;
    final last = _lastAttempt;
    if (_download != null ||
        (last != null && now.difference(last).abs() < retryAfter)) {
      return;
    }
    _refresh = _fetch().then<void>(
      (_) {},
      onError: (Object e) => debugPrint('수유실 목록 갱신 실패: $e'),
    );
  }

  /// 동시에 여러 번 불려도 한 번만 받는다.
  Future<_Snapshot> _fetch() =>
      _download ??= _fetchAll().whenComplete(() => _download = null);

  Future<_Snapshot> _fetchAll() async {
    _lastAttempt = _now();
    final rooms = await _fetchRooms();
    final ratings = await _fetchRatings();
    for (final room in rooms) {
      final rating = ratings[room['id']];
      room['avg_total'] = rating?['avg_total'];
      room['review_count'] = rating?['review_count'];
    }
    final snapshot = _Snapshot(_now(), rooms);
    _snapshot = snapshot;
    try {
      await _write(snapshot);
    } catch (e) {
      // 저장하지 못해도 이번 실행에서는 받은 목록을 쓴다.
      debugPrint('수유실 목록 저장 실패: $e');
    }
    return snapshot;
  }

  Future<List<Map<String, dynamic>>> _fetchRooms() async {
    final rooms = <Map<String, dynamic>>[];
    int? total;
    Object? lastId;
    do {
      var filter = _client()
          .schema(SupabaseConstants.schema)
          .from(SupabaseConstants.nursingRoomTable)
          .select('id, name, road_address, floor_info, lat, lng')
          .eq('status', 'ACTIVE');
      if (lastId != null) filter = filter.gt('id', lastId);
      final query = filter.order('id', ascending: true).limit(pageSize);

      final List<Map<String, dynamic>> page;
      // 전체 개수는 처음 한 번만 묻는다.
      if (total == null) {
        final response = await query.count(CountOption.exact);
        page = response.data;
        total = response.count;
      } else {
        page = await query;
      }
      if (page.isEmpty) break;
      rooms.addAll(page);
      lastId = page.last['id'] as Object;
    } while (rooms.length < total);

    if (rooms.isEmpty || rooms.length < total) {
      throw StateError('수유실 목록을 다 받지 못했습니다: ${rooms.length}/$total');
    }
    return rooms;
  }

  /// 리뷰가 있는 수유실의 평점만 받는다.
  Future<Map<Object?, Map<String, dynamic>>> _fetchRatings() async {
    final ratings = <Object?, Map<String, dynamic>>{};
    Object? lastId;
    while (true) {
      var filter = _client()
          .schema(SupabaseConstants.schema)
          .from(SupabaseConstants.nursingRoomRatingView)
          .select('nursing_room_id, avg_total, review_count')
          .gt('review_count', 0);
      if (lastId != null) filter = filter.gt('nursing_room_id', lastId);
      final page = await filter
          .order('nursing_room_id', ascending: true)
          .limit(pageSize);
      if (page.isEmpty) return ratings;
      for (final rating in page) {
        ratings[rating['nursing_room_id']] = rating;
      }
      lastId = page.last['nursing_room_id'] as Object;
    }
  }

  Future<File> _file() async => File('${(await _directory()).path}/$fileName');

  /// 저장본이 없거나 깨졌거나 형식이 다르면 null.
  Future<_Snapshot?> _read() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      return await compute(_decode, await file.readAsString());
    } catch (e) {
      debugPrint('수유실 저장본을 읽지 못함: $e');
      return null;
    }
  }

  Future<void> _write(_Snapshot snapshot) async {
    final file = await _file();
    await file.parent.create(recursive: true);
    // 쓰다가 앱이 꺼져도 이전 저장본이 남게 다른 이름에 쓴 뒤 바꾼다.
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      await compute(_encode, snapshot),
      flush: true,
    );
    await temporary.rename(file.path);
  }
}

class _Snapshot {
  _Snapshot(this.savedAt, this.rooms);

  final DateTime savedAt;
  final List<Map<String, dynamic>> rooms;
}

String _encode(_Snapshot snapshot) => jsonEncode({
  'version': NursingRoomRepository.formatVersion,
  'saved_at': snapshot.savedAt.toUtc().toIso8601String(),
  'rooms': snapshot.rooms,
});

_Snapshot? _decode(String text) {
  final json = jsonDecode(text) as Map<String, dynamic>;
  if (json['version'] != NursingRoomRepository.formatVersion) return null;
  final rooms = (json['rooms'] as List).cast<Map<String, dynamic>>().toList();
  if (rooms.isEmpty) return null;
  // 나중에 화면에서 멈추지 않게 값의 형식을 여기서 확인한다.
  for (final room in rooms) {
    if (room['id'] == null ||
        room['name'] is! String? ||
        room['road_address'] is! String? ||
        room['floor_info'] is! String? ||
        room['lat'] is! num? ||
        room['lng'] is! num? ||
        room['avg_total'] is! num? ||
        room['review_count'] is! num?) {
      return null;
    }
  }
  return _Snapshot(DateTime.parse(json['saved_at'] as String), rooms);
}

/// [rooms] 가운데 [lat], [lng]에서 [radiusM] 안에 있는 것을 가까운 순으로.
/// 거리가 같으면 id 순이다. 좌표가 없는 행은 뺀다.
@visibleForTesting
List<Map<String, dynamic>> nearbyRooms(
  List<Map<String, dynamic>> rooms,
  double lat,
  double lng,
  double radiusM,
) {
  // 위도 1도는 110km보다 길다. 거리를 계산하기 전에 먼 곳을 먼저 거른다.
  final latRange = radiusM / 110000;
  final lngRange =
      latRange / math.max(0.01, math.cos(lat.abs() * math.pi / 180 + latRange));

  final found = <(double, Map<String, dynamic>)>[];
  for (final room in rooms) {
    final roomLat = (room['lat'] as num?)?.toDouble();
    final roomLng = (room['lng'] as num?)?.toDouble();
    if (roomLat == null || roomLng == null) continue;
    if ((roomLat - lat).abs() > latRange || (roomLng - lng).abs() > lngRange) {
      continue;
    }
    final distance = geodesicDistance(lat, lng, roomLat, roomLng);
    if (distance <= radiusM) found.add((distance, room));
  }
  found.sort((a, b) {
    final byDistance = a.$1.compareTo(b.$1);
    return byDistance != 0
        ? byDistance
        : Comparable.compare(
            a.$2['id'] as Comparable,
            b.$2['id'] as Comparable,
          );
  });
  return [for (final (_, room) in found) room];
}
