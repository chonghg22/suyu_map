import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/supabase_constants.dart';

/// 즐겨찾기는 휴대폰 안에 수유실 ID만 저장한다. 최근에 추가한 것이 앞에 온다.
class FavoriteRepository {
  static const _key = 'favorite_room_ids';

  // ID를 조회 주소에 넣으므로 한 번에 묻는 개수를 제한한다.
  static const _chunkSize = 100;

  /// 이전 판이 저장했고 지금은 쓰지 않는 값을 지운다.
  static Future<void> removeUnusedData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('device_id');
  }

  Future<List<String>> _ids() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      return prefs.getStringList(_key) ?? [];
    } catch (_) {
      // 저장값의 형식이 다르면 빈 목록으로 본다. 다음 저장 때 덮어쓴다.
      return [];
    }
  }

  Future<void> _save(List<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setStringList(_key, ids)) {
      throw Exception('즐겨찾기를 저장하지 못했습니다.');
    }
  }

  Future<bool> isFavorite(String nursingRoomId) async =>
      (await _ids()).contains(nursingRoomId);

  Future<void> addFavorite(String nursingRoomId) async {
    final ids = await _ids();
    if (ids.contains(nursingRoomId)) return;
    await _save([nursingRoomId, ...ids]);
  }

  Future<void> removeFavorite(String nursingRoomId) async {
    final ids = await _ids();
    await _save(ids.where((id) => id != nursingRoomId).toList());
  }

  /// 저장한 순서대로 수유실 표시 정보를 읽는다. 표에서 사라진 ID는 건너뛴다.
  Future<List<Map<String, dynamic>>> getFavorites() async {
    final ids = await _ids();
    if (ids.isEmpty) return [];

    final rooms = <String, Map<String, dynamic>>{};
    for (var start = 0; start < ids.length; start += _chunkSize) {
      final result = await Supabase.instance.client
          .schema(SupabaseConstants.schema)
          .from(SupabaseConstants.nursingRoomTable)
          .select('id, name, road_address, floor_info')
          .inFilter('id', ids.skip(start).take(_chunkSize).toList());
      for (final room in result) {
        rooms[room['id'].toString()] = room;
      }
    }
    return [
      for (final id in ids)
        if (rooms[id] != null) rooms[id]!,
    ];
  }
}
