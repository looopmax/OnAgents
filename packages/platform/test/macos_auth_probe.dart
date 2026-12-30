// Debug-only entrypoint compiled by tool/check_macos_launch.py --auth.
// The provider and browser are synthetic. Session storage and the completed
// login's Flutter -> Cocoa method call use the production implementations.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:onagents_platform/src/auth/github_auth.dart';
import 'package:onagents_platform/src/auth/native_auth.dart';
import 'package:onagents_platform/src/auth/supabase.dart';

const _probe = MethodChannel('local.auth.probe');

class _TestDesktop extends DesktopAuth {
  _TestDesktop()
    : super.macos(directory: Directory.systemTemp.createTempSync('auth-'));

  @override
  Future<Uri> authorize(Uri url) async {
    if (url.host != 'fixture.invalid' ||
        url.queryParameters['redirect_to'] != redirect.toString() ||
        url.queryParameters['provider'] != 'github') {
      throw StateError('Unexpected browser route');
    }
    // Simulate leaving the client without launching a real browser.
    await _probe.invokeMethod<void>('leave');
    return redirect.replace(queryParameters: {'code': 'fixture-code'});
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const ColoredBox(color: Color(0xff183a33)));
  try {
    await WidgetsBinding.instance.endOfFrame;
    final auth = _TestDesktop();
    final login = GitHubLogin(
      platform: auth,
      loadProject: () async =>
          AuthProject('https://fixture.invalid', 'sb_publishable_fixture'),
      client: MockClient((request) async {
        if (request.url.host != 'fixture.invalid' ||
            request.url.path != '/auth/v1/token' ||
            jsonDecode(request.body)['auth_code'] != 'fixture-code') {
          throw StateError('unexpected mock request');
        }
        return http.Response(
          jsonEncode({
            'access_token': 'local_access',
            'refresh_token': 'local_refresh',
            'expires_in': 3600,
            'user': {
              'id': 'fixture',
              'app_metadata': {'provider': 'github'},
              'user_metadata': {'user_name': 'local_test'},
            },
          }),
          200,
        );
      }),
    );
    await login.signIn();
    if (login.account?.id != 'fixture' ||
        (await auth.read())?['user_id'] != 'fixture') {
      throw StateError('session was not committed');
    }
    await _probe.invokeMethod<void>('verify');
    login.dispose();
  } catch (_) {
    await _probe.invokeMethod<void>('failed');
  }
}
