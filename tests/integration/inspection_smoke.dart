// Exercise the same owner-only operation on IPC and the portable ABI.
import 'package:onagents_client_sdk/onagents_client_sdk.dart';

import 'smoke_support.dart' show check, log;

void checkAcp(AcpService service, String source) {
  check(
    service.name == 'onagents-harness' &&
        service.title == 'OnAgents Harness' &&
        RegExp(r'^\d{1,5}\.\d{1,5}\.\d{1,5}$').hasMatch(service.version) &&
        service.protocolVersion == 1 &&
        service.supportedProtocolVersions.length == 2 &&
        service.supportedProtocolVersions.first == 1 &&
        service.supportedProtocolVersions.last == 2 &&
        service.transport == 'stdio' &&
        service.textPrompt &&
        service.cancellation &&
        service.modelReady,
    '$source: missing ACP v1/v2 text, cancellation or configured model',
  );
}

Future<void> exerciseInspection(
  ConversationClient viewer,
  ConversationClient home, {
  required bool running,
}) async {
  final a = HostInspector(viewer.transport, viewer.owner);
  final b = HostInspector(home.transport, home.owner);
  final before = await viewer.read('');
  final atHome = (await home.read('')).accountDirectory;
  final peer = before.accountDirectory.devices.singleWhere(
    (d) => d.id == atHome.localDeviceId,
  );
  final viewerDevice = atHome.devices.singleWhere(
    (d) => d.id == before.accountDirectory.localDeviceId,
  );
  Future<InspectionResult> query() async {
    final sent = await a.perform(peer, InspectionAction.REQUEST_HOST_STATUS);
    check(
      sent.state == InspectionState.INSPECTION_PENDING && !sent.hasReport(),
      'no pending inspection',
    );
    final stop = DateTime.now().add(const Duration(seconds: 45));
    while (DateTime.now().isBefore(stop)) {
      final view = await a.perform(peer, InspectionAction.CHECK_HOST_STATUS);
      check(view.requestId == sent.requestId, 'replaced inspection');
      if (view.state != InspectionState.INSPECTION_PENDING) return view;
      await Future<void>.delayed(const Duration(milliseconds: 375));
    }
    throw StateError('inspection timed out');
  }

  Future<void> denied() async {
    final closed = await query();
    check(
      closed.state == InspectionState.INSPECTION_DENIED && !closed.hasReport(),
      'disclosed a closed Host',
    );
  }

  if (!running) {
    var rejected = false;
    try {
      await a.perform(peer, InspectionAction.SHARE_HOST_STATUS);
    } on InspectionFailure {
      rejected = true;
    }
    check(rejected, 'controller granted access to a nonexistent model');
    await denied();
  }
  final access = await b.perform(
    viewerDevice,
    InspectionAction.SHARE_HOST_STATUS,
  );
  check(
    access.shareSeconds > 0 && access.shareSeconds <= 300,
    'no temporary permission',
  );
  final local = await home.transport.request(
    Command(version: protocolVersion, operation: Operation.SYNC),
  );
  check(
    local.error.isEmpty && local.hasSnapshot(),
    'could not read Host profile',
  );
  checkAcp(local.snapshot.acp, 'desktop');
  final seen = await query();
  check(
    seen.state == InspectionState.INSPECTION_READY &&
        seen.report.apiConfigured &&
        seen.report.apiDefault &&
        seen.report.defaultModel == 'fixture-model' &&
        seen.report.work == (running ? HostWork.WORK_CHAT : HostWork.WORK_IDLE),
    'incorrect work or model status',
  );
  checkAcp(seen.report.acp, 'authorized status');
  check(
    seen.report.acp == local.snapshot.acp,
    'ACP projection differs from local Host',
  );
  final stop = await b.perform(
    viewerDevice,
    InspectionAction.STOP_SHARING_HOST_STATUS,
  );
  check(stop.shareSeconds == 0, 'permission not revoked');
  if (!running) await denied();
  final after = await viewer.read('');
  check(
    after.lastThread == before.lastThread && after.pending == before.pending,
    'inspection touched the selected chat',
  );
  log(
    running
        ? 'PASS  scoped Host report sampled a running remote inference without interrupting it'
        : 'PASS  controller saw a model only after grant and lost access on revocation',
  );
}
