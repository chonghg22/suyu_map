import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:mammazone/features/detail/detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// 앱이 없을 때처럼 예외를 던지는 가짜 실행기.
class _FakeLauncher extends UrlLauncherPlatform {
  final launched = <String>[];
  bool Function(String url) canOpen = (_) => true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    if (!canOpen(url)) throw Exception('ACTIVITY_NOT_FOUND');
    return true;
  }
}

Map<String, dynamic> _room(String? source) => {
  'id': '1',
  'name': '수유실',
  'lat': 37.5,
  'lng': 127.0,
  'road_address': '주소',
  'source': source,
  'stroller_rental': false,
  'has_kids_zone': false,
  'has_disabled_toilet': source == 'CULTURE_2023',
};

void main() {
  String? source = 'CULTURE_2023';
  var allNull = false;
  late _FakeLauncher launcher;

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
        final path = request.url.path;
        final room = _room(source);
        if (allNull) {
          room['stroller_rental'] = null;
          room['has_kids_zone'] = null;
          room['has_disabled_toilet'] = null;
        }
        final body = path.endsWith('/nursing_room') ? [room] : [];
        return http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
          request: request,
        );
      }),
    );
  });

  setUp(() {
    allNull = false;
    launcher = _FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
  });

  Future<void> open(WidgetTester tester, String? roomSource) async {
    source = roomSource;
    await tester.pumpWidget(const MaterialApp(home: DetailScreen(id: '1')));
    await tester.pumpAndSettle();
  }

  testWidgets('문화 자료는 편의시설 있음과 없음을 보인다', (tester) async {
    await open(tester, 'CULTURE_2023');
    expect(find.text('가족화장실'), findsOneWidget);
    expect(find.text('장애인화장실'), findsNothing);
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsNWidgets(2));
    expect(find.text('편의시설 정보 없음'), findsNothing);
  });

  for (final other in ['PUBLIC_2022', null, '', 'NEW_2027', 'USER']) {
    testWidgets('출처가 $other이면 X 대신 정보 없음을 보인다', (tester) async {
      await open(tester, other);
      expect(find.text('편의시설 정보 없음'), findsOneWidget);
      expect(find.byIcon(Icons.cancel), findsNothing);
      expect(find.text('가족화장실'), findsNothing);
    });
  }

  testWidgets('문화 자료라도 값이 없으면 정보 없음을 보인다', (tester) async {
    allNull = true;
    await open(tester, 'CULTURE_2023');
    expect(find.text('편의시설 정보 없음'), findsOneWidget);
    expect(find.byIcon(Icons.cancel), findsNothing);
  });

  testWidgets('준비 중인 버튼은 없고 즐겨찾기와 길찾기 버튼만 있다', (tester) async {
    await open(tester, 'CULTURE_2023');
    expect(find.text('리뷰 작성'), findsNothing);
    expect(find.text('정보 수정 제안'), findsNothing);
    expect(find.text('즐겨찾기 추가'), findsOneWidget);
    expect(find.text('네이버 지도'), findsOneWidget);
    expect(find.text('카카오맵'), findsOneWidget);
  });

  testWidgets('지도 안내는 연달아 눌러도 쌓이지 않는다', (tester) async {
    launcher.canOpen = (_) => false;
    await open(tester, 'CULTURE_2023');
    for (var i = 0; i < 3; i++) {
      await tester.tap(find.text('네이버 지도'));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    // 표시 시간이 지난 뒤에 다음 안내가 이어 나오지 않는다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('네이버 웹 지도에는 좌표를 넣는다', (tester) async {
    launcher.canOpen = (url) => url.startsWith('https');
    await open(tester, 'CULTURE_2023');
    await tester.tap(find.text('네이버 지도'));
    await tester.pumpAndSettle();
    final query = Uri.parse(launcher.launched.last).queryParameters;
    expect(query['lat'], '37.5');
    expect(query['lng'], '127.0');
    expect(query['title'], '수유실');
  });

  for (final (button, appScheme, webHost) in [
    ('네이버 지도', 'nmap://place?', 'https://m.map.naver.com/'),
    ('카카오맵', 'kakaomap://look?', 'https://map.kakao.com/'),
  ]) {
    testWidgets('$button: 앱이 있으면 앱만 연다', (tester) async {
      await open(tester, 'CULTURE_2023');
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(launcher.launched, [startsWith(appScheme)]);
    });

    testWidgets('$button: 앱이 없으면 웹 지도를 연다', (tester) async {
      launcher.canOpen = (url) => url.startsWith('https');
      await open(tester, 'CULTURE_2023');
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(launcher.launched, [startsWith(appScheme), startsWith(webHost)]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('$button: 둘 다 못 열면 안내한다', (tester) async {
      launcher.canOpen = (_) => false;
      await open(tester, 'CULTURE_2023');
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
      expect(find.textContaining('지도를 열 수 없습니다'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
