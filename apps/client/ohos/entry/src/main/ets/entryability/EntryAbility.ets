import { FlutterAbility, FlutterEngine, FlutterShellArgs } from '@ohos/flutter_ohos';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { HarnessChannel } from './HarnessChannel';
import { GitHubChannel } from './GitHubChannel';

export default class EntryAbility extends FlutterAbility {
  private harness?: HarnessChannel;
  private github?: GitHubChannel;
  private visible: boolean = false;

  // This exported launcher only activates the singleton. It never accepts
  // an external route, alternate Dart entrypoint, OAuth code or engine flag.
  getFlutterShellArgs(): FlutterShellArgs {
    return new FlutterShellArgs();
  }

  getDartEntrypointArgs(): Array<string> {
    return [];
  }

  getDartEntrypointFunctionName(): string {
    return 'main';
  }

  getInitialRoute(): string {
    return '';
  }

  configureFlutterEngine(engine: FlutterEngine): void {
    super.configureFlutterEngine(engine);
    GeneratedPluginRegistrant.registerWith(engine);
    this.detachChannels();
    const messenger = engine.getDartExecutor().getBinaryMessenger();
    this.harness = new HarnessChannel(messenger);
    this.github = new GitHubChannel(messenger, this.context);
    if (this.visible) {
      this.harness.foreground(this.context.filesDir);
    }
  }

  onForeground(): void {
    this.visible = true;
    this.harness?.foreground(this.context.filesDir);
    super.onForeground();
  }

  onBackground(): void {
    this.visible = false;
    this.harness?.background();
    super.onBackground();
  }

  private detachChannels(): void {
    this.harness?.detach();
    this.github?.detach();
    this.harness = undefined;
    this.github = undefined;
  }

  cleanUpFlutterEngine(engine: FlutterEngine): void {
    this.detachChannels();
    super.cleanUpFlutterEngine(engine);
  }

  onDestroy(): void {
    this.visible = false;
    this.detachChannels();
    super.onDestroy();
  }
}
