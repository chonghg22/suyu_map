import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mammazone/features/mypage/mypage_screen.dart';

void main() {
  Future<void> pump(WidgetTester tester, UrlOpener openUrl) =>
      tester.pumpWidget(MaterialApp(home: MypageScreen(openUrl: openUrl)));

  testWidgets('방침과 문의를 누르면 해당 주소를 연다', (tester) async {
    final opened = <Uri>[];
    await pump(tester, (uri) async {
      opened.add(uri);
      return true;
    });

    await tester.tap(find.text('개인정보처리방침'));
    await tester.tap(find.text('문의하기'));
    await tester.pumpAndSettle();

    expect(opened.map((u) => u.toString()), [
      privacyPolicyUrl,
      'mailto:$contactEmail',
    ]);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('열 수 없으면 안내를 보인다', (tester) async {
    await pump(tester, (_) async => false);

    await tester.tap(find.text('개인정보처리방침'));
    await tester.pumpAndSettle();

    expect(find.textContaining(privacyPolicyUrl), findsOneWidget);
  });

  testWidgets('여는 중에 예외가 나도 안내를 보인다', (tester) async {
    await pump(tester, (_) async => throw Exception('no app'));

    await tester.tap(find.text('문의하기'));
    await tester.pumpAndSettle();

    expect(find.textContaining('메일 앱을 열 수 없습니다'), findsOneWidget);
  });

  test('문의 메일과 방침 주소가 방침 문서와 맞는다', () {
    final policy = File('PRIVACY_POLICY.md').readAsStringSync();

    expect(policy, contains(contactEmail));
    expect(privacyPolicyUrl, endsWith('/PRIVACY_POLICY.md'));
  });
}
