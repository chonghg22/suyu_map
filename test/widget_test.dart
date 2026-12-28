import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:mammazone/core/router/app_router.dart';
import 'package:mammazone/main.dart';
import 'package:mammazone/shared/widgets/main_shell.dart';

// 지도, 상세, 즐겨찾기 화면은 네이버 지도와 Supabase가 필요해 여기서 띄우지 않는다.
void main() {
  testWidgets('앱이 테마와 하단 탭을 갖추고 뜬다', (tester) async {
    // 첫 화면(지도)을 만들지 않도록 플러그인이 필요 없는 화면에서 시작한다.
    appRouter.go('/mypage');
    await tester.pumpWidget(const SuyuMapApp());
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, '맘마존');
    expect(find.text('개인정보처리방침'), findsOneWidget);
    expect(find.text('문의하기'), findsOneWidget);
    for (final label in ['지도', '즐겨찾기', '마이페이지']) {
      expect(find.widgetWithText(NavigationBar, label), findsOneWidget);
    }
  });

  testWidgets('하단 탭을 누르면 해당 경로로 이동하고 선택이 바뀐다', (tester) async {
    final router = GoRouter(
      routes: [
        ShellRoute(
          builder: (context, state, child) => MainShell(child: child),
          routes: [
            for (final path in ['/', '/favorites', '/mypage'])
              GoRoute(path: path, builder: (_, __) => Text('화면 $path')),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));

    for (final (label, path, index) in [
      ('즐겨찾기', '/favorites', 1),
      ('마이페이지', '/mypage', 2),
      ('지도', '/', 0),
    ]) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();

      expect(find.text('화면 $path'), findsOneWidget);
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      expect(bar.selectedIndex, index);
    }
  });
}
