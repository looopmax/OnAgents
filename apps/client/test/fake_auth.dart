import 'dart:async';

import 'package:onagents_platform/onagents_platform.dart';

class FakeAuth implements GitHubAuth {
  FakeAuth({this.signedIn = true});
  bool signedIn;
  final events = StreamController<AuthProblem>.broadcast();
  Completer<void>? login;
  int attempts = 0;
  int logouts = 0;

  @override
  GitHubAccount? get account =>
      signedIn ? const GitHubAccount('test-user', '测试用户', 'tester') : null;
  @override
  Stream<AuthProblem> get invalidations => events.stream;
  @override
  Future<bool> restore() async => signedIn;
  @override
  Future<void> signIn() async {
    attempts++;
    login = Completer<void>();
    await login!.future;
    signedIn = true;
  }

  @override
  bool Function(String)? manualReturn;

  @override
  Future<void> cancel() async => login?.completeError(AuthProblem.cancelled);
  @override
  Future<void> signOut() async {
    logouts++;
    signedIn = false;
  }

  @override
  void resume() {}
  @override
  void dispose() => events.close();
}
