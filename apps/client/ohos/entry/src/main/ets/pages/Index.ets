import { common } from '@kit.AbilityKit';
import { FlutterPage } from '@ohos/flutter_ohos';

@Entry({ useSharedStorage: true })
@Component
struct Index {
  @LocalStorageLink('viewId') viewId: string = '';

  build() {
    Column() {
      FlutterPage({ viewId: this.viewId })
    }
  }

  onBackPress(): boolean {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    if (!context) {
      return false;
    }
    context.eventHub.emit('EVENT_BACK_PRESS');
    return true;
  }
}
