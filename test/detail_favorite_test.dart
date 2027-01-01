import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:mammazone/features/detail/detail_screen.dart';
import 'package:mammazone/features/favorite/favorite_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// 저장이 실패하는 휴대폰 저장소.
class _FailingStore extends InMemorySharedPreferencesStore {
  _FailingStore([Map<String, Object> data = const {}]) : super.withData(data);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:1',
      anonKey: 'test',
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient((request) async {
        final body = request.url.path.endsWith('/nursing_room')
            ? [
                {'id': 1, 'name': '수유실', 'source': 'CULTURE_2023'},
              ]
            : [];
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
  });

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(const MaterialApp(home: DetailScreen(id: '1')));
    await tester.pumpAndSettle();
  }

  Future<List<String>?> saved() async => (await SharedPreferences.getInstance())
      .getStringList('favorite_room_ids');

  testWidgets('상세의 버튼으로 추가하고 제거한다', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await open(tester);

    await tester.tap(find.text('즐겨찾기 추가'));
    await tester.pumpAndSettle();
    expect(await saved(), ['1']);
    // 아래 안내가 사라진 뒤에 다시 누른다.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    await tester.tap(find.text('즐겨찾기 제거'));
    await tester.pumpAndSettle();
    expect(await saved(), isEmpty);
  });

  testWidgets('저장값이 깨져도 상세는 열린다', (tester) async {
    SharedPreferences.setMockInitialValues({'favorite_room_ids': 'broken'});
    await open(tester);

    expect(find.text('수유실'), findsOneWidget);
    expect(find.text('즐겨찾기 추가'), findsOneWidget);
  });

  testWidgets('저장에 실패하면 알리고 버튼은 그대로다', (tester) async {
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = _FailingStore();
    await open(tester);

    await tester.tap(find.text('즐겨찾기 추가'));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기에 추가하지 못했습니다.'), findsOneWidget);
    expect(find.text('즐겨찾기 추가'), findsOneWidget);
  });

  testWidgets('목록에서 제거에 실패하면 알리고 항목은 남는다', (tester) async {
    SharedPreferences.resetStatic();
    SharedPreferencesStorePlatform.instance = _FailingStore({
      'flutter.favorite_room_ids': ['1'],
    });
    await tester.pumpWidget(const MaterialApp(home: FavoriteScreen()));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('즐겨찾기 제거'));
    await tester.pumpAndSettle();
    expect(find.text('즐겨찾기에서 제거하지 못했습니다.'), findsOneWidget);
    expect(find.text('수유실'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
