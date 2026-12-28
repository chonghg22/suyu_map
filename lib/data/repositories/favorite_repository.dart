import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/constants/supabase_constants.dart';

/// 즐겨찾기는 휴대폰 안에 수유실 ID만 저장한다. 최근에 추가한 것이 앞에 온다.
class FavoriteRepository {
  static const _key = 'favorite_room_ids';

  /// 이전 판이 저장했고 지금은 쓰지 않는 값을 지운다.
  static Future<void> removeUnusedData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('device_id');
  }

  Future<List<String>> _ids() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key) ?? [];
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

    final result = await Supabase.instance.client
        .schema(SupabaseConstants.schema)
        .from(SupabaseConstants.nursingRoomTable)
        .select('id, name, road_address, floor_info')
        .inFilter('id', ids);

    final rooms = {for (final room in result) room['id'].toString(): room};
    return [
      for (final id in ids)
        if (rooms[id] != null) rooms[id]!,
    ];
  }
}
