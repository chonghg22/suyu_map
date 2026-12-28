import 'package:url_launcher/url_launcher.dart';

/// 지도 앱을 열고, 열 수 없으면 웹 지도를 연다.
///
/// 앱이 설치돼 있지 않으면 [launchUrl]이 false를 돌려주지 않고 예외를 던질 수 있다.
/// 둘 다 열지 못하면 false를 돌려준다.
Future<bool> openMapWithFallback(Uri appUri, Uri webUri) async {
  for (final uri in [appUri, webUri]) {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        return true;
      }
    } catch (_) {
      // 다음 주소를 시도한다.
    }
  }
  return false;
}
