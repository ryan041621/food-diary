import 'dart:async';
import 'dart:io';

import 'package:url_launcher_android/url_launcher_android.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// 외부 주소를 바로 열 수 있는지. 아니면 화면이 주소를 글자로 보여 준다.
final canOpenExternal = Platform.isAndroid;

// 네이버 지도 앱이 있으면 시스템이 앱으로, 없으면 브라우저로 연다.
void openExternal(Uri target) {
  if (!canOpenExternal) return;
  unawaited(
    UrlLauncherAndroid()
        .launchUrl(
          target.toString(),
          const LaunchOptions(mode: PreferredLaunchMode.externalApplication),
        )
        .catchError((Object _) => false),
  );
}
