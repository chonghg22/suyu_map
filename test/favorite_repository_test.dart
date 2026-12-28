import 'package:flutter_test/flutter_test.dart';
import 'package:mammazone/data/repositories/favorite_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('추가하고 지운 결과가 휴대폰에 남는다', () async {
    final repo = FavoriteRepository();
    await repo.addFavorite('1');
    await repo.addFavorite('2');
    await repo.addFavorite('1');

    expect(await FavoriteRepository().isFavorite('1'), isTrue);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList('favorite_room_ids'), ['2', '1']);

    await repo.removeFavorite('1');
    expect(await repo.isFavorite('1'), isFalse);
    expect(await repo.isFavorite('2'), isTrue);
  });

  test('저장한 것이 없으면 서버에 묻지 않는다', () async {
    // Supabase를 초기화하지 않았으므로 조회하면 실패한다.
    expect(await FavoriteRepository().getFavorites(), isEmpty);
  });

  test('저장값이 깨졌으면 빈 목록으로 보고 다시 저장할 수 있다', () async {
    SharedPreferences.setMockInitialValues({'favorite_room_ids': 'broken'});
    final repo = FavoriteRepository();

    expect(await repo.isFavorite('1'), isFalse);
    expect(await repo.getFavorites(), isEmpty);
    await repo.addFavorite('1');
    expect(await repo.isFavorite('1'), isTrue);
  });

  test('더 쓰지 않는 저장값만 지운다', () async {
    SharedPreferences.setMockInitialValues({
      'device_id': 'old',
      'favorite_room_ids': ['1'],
    });
    await FavoriteRepository.removeUnusedData();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('device_id'), isFalse);
    expect(prefs.getStringList('favorite_room_ids'), ['1']);
  });
}
