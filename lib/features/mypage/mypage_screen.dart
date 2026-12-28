import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

const String privacyPolicyUrl =
    'https://github.com/chonghg22/suyu_map/blob/main/PRIVACY_POLICY.md';
const String contactEmail = 'chonghg22@gmail.com';

/// 주소를 앱 밖에서 연다. 열지 못하면 false를 돌려주거나 예외를 던진다.
typedef UrlOpener = Future<bool> Function(Uri uri);

Future<bool> _openExternally(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

class MypageScreen extends StatelessWidget {
  const MypageScreen({super.key, this.openUrl = _openExternally});

  final UrlOpener openUrl;

  Future<void> _open(BuildContext context, Uri uri, String failureMessage) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await openUrl(uri);
    } catch (e) {
      debugPrint('주소를 열지 못함: $e');
    }
    if (opened) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(failureMessage)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('마이페이지')),
      body: ListView(
        children: [
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('개인정보처리방침'),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: () => _open(
              context,
              Uri.parse(privacyPolicyUrl),
              '방침을 열 수 없습니다. 브라우저에서 확인해 주세요: $privacyPolicyUrl',
            ),
          ),
          ListTile(
            leading: const Icon(Icons.mail_outline),
            title: const Text('문의하기'),
            subtitle: const Text(contactEmail),
            onTap: () => _open(
              context,
              Uri(scheme: 'mailto', path: contactEmail),
              '메일 앱을 열 수 없습니다. $contactEmail 로 보내 주세요.',
            ),
          ),
        ],
      ),
    );
  }
}
