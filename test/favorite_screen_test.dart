import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:mammazone/data/repositories/favorite_repository.dart';
import 'package:mammazone/features/favorite/favorite_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _empty = '즐겨찾기한 수유실이 없습니다.';
const _failed = '즐겨찾기를 불러오지 못했습니다.';

void main() {
  var fail = false;
  final requests = <http.BaseRequest>[];
  // 서버에는 1번과 2번만 있다.
  final rooms = [
    for (final id in [1, 2])
      {'id': id, 'name': '수유실 $id', 'road_address': '주소 $id'},
  ];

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
        requests.add(request);
        return http.Response.bytes(
          utf8.encode(jsonEncode(fail ? {'message': 'fail'} : rooms)),
          fail ? 400 : 200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
  });

  setUp(() {
    fail = false;
    requests.clear();
  });

  Future<void> open(WidgetTester tester, List<String> saved) async {
    SharedPreferences.setMockInitialValues({'favorite_room_ids': saved});
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (context, state) => const FavoriteScreen()),
        GoRoute(
          path: '/detail/:id',
          builder: (context, state) => Scaffold(
            body: TextButton(
              onPressed: () async {
                await FavoriteRepository().removeFavorite(
                  state.pathParameters['id']!,
                );
                if (context.mounted) context.pop();
              },
              child: const Text('상세에서 제거'),
            ),
          ),
        ),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
  }

  testWidgets('저장한 순서로 보이고 사라진 ID는 건너뛴다', (tester) async {
    await open(tester, ['2', '99', '1']);

    expect(find.byType(ListTile), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('수유실 2')).dy,
      lessThan(tester.getTopLeft(find.text('수유실 1')).dy),
    );
    // 서버에는 수유실 표에서 저장한 ID만 묻는다.
    expect(requests.map((r) => r.url.path), ['/rest/v1/nursing_room']);
    expect(requests.single.url.queryParameters['id'], 'in.("2","99","1")');
    expect(tester.takeException(), isNull);
  });

  testWidgets('100개씩 나눠 조회하고 순서를 지킨다', (tester) async {
    await open(tester, ['1', for (var i = 0; i < 200; i++) '${1000 + i}', '2']);

    expect(
      [
        for (final r in requests)
          r.url.queryParameters['id']!.split(',').length,
      ],
      [100, 100, 2],
    );
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(
      tester.getTopLeft(find.text('수유실 1')).dy,
      lessThan(tester.getTopLeft(find.text('수유실 2')).dy),
    );
  });

  testWidgets('상세에서 지우고 돌아오면 목록이 갱신된다', (tester) async {
    await open(tester, ['1', '2']);
    await tester.tap(find.text('수유실 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('상세에서 제거'));
    await tester.pumpAndSettle();

    expect(find.text('수유실 1'), findsNothing);
    expect(find.text('수유실 2'), findsOneWidget);
  });

  testWidgets('목록에서 지운다', (tester) async {
    await open(tester, ['1']);
    await tester.tap(find.byTooltip('즐겨찾기 제거'));
    await tester.pumpAndSettle();

    expect(find.text(_empty), findsOneWidget);
    expect(await FavoriteRepository().isFavorite('1'), isFalse);
  });

  testWidgets('조회 실패는 없음으로 보이지 않고 다시 시도할 수 있다', (tester) async {
    fail = true;
    await open(tester, ['1']);
    expect(find.text(_failed), findsOneWidget);
    expect(find.text(_empty), findsNothing);

    fail = false;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('수유실 1'), findsOneWidget);
    expect(find.text(_failed), findsNothing);
  });
}
