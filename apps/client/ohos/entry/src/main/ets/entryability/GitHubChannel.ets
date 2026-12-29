import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { util } from '@kit.ArkTS';
import { BinaryMessenger, MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import { ProtectedRecords, SessionStore } from './SessionStore';
import { isGitHubLogin } from './GitHubURL';

const ENCODER = util.TextEncoder.create('utf-8');

class AssetRecords implements ProtectedRecords {
  private alias(slot: number, index: number): Uint8Array {
    return ENCODER.encodeInto('onagents.github.v1.' + slot + '.' + index);
  }

  private label(slot: number): Uint8Array {
    return ENCODER.encodeInto('onagents.github.v1.' + slot);
  }

  async get(slot: number, index: number): Promise<Uint8Array | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.alias(slot, index));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const rows = await asset.query(query);
      if (rows.length === 0) {
        return null;
      }
      const value = rows[0].get(asset.Tag.SECRET);
      if (!(value instanceof Uint8Array)) {
        throw new Error('storage');
      }
      return value;
    } catch (error) {
      if ((error as BusinessError).code === asset.ErrorCode.NOT_FOUND) {
        return null;
      }
      throw new Error('storage');
    }
  }

  async put(slot: number, index: number, value: Uint8Array): Promise<void> {
    const row: asset.AssetMap = new Map();
    row.set(asset.Tag.ALIAS, this.alias(slot, index));
    row.set(asset.Tag.SECRET, value);
    row.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
    row.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    row.set(asset.Tag.IS_PERSISTENT, false);
    row.set(asset.Tag.DATA_LABEL_NORMAL_1, this.label(slot));
    row.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(row);
    } catch (error) {
      throw new Error('storage');
    }
  }

  async remove(slot: number): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.DATA_LABEL_NORMAL_1, this.label(slot));
    try {
      await asset.remove(query);
    } catch (error) {
      if ((error as BusinessError).code !== asset.ErrorCode.NOT_FOUND) {
        throw new Error('storage');
      }
    }
  }
}

export class GitHubChannel implements MethodCallHandler {
  private static tail: Promise<void> = Promise.resolve();
  private readonly sessions: SessionStore = new SessionStore(new AssetRecords());
  private readonly channel: MethodChannel;
  private readonly context: common.UIAbilityContext;
  private closed: boolean = false;

  constructor(messenger: BinaryMessenger, context: common.UIAbilityContext) {
    this.context = context;
    this.channel = new MethodChannel(messenger, 'dev.looopmax.onagents/github.v1');
    this.channel.setMethodCallHandler(this);
  }

  detach(): void {
    this.closed = true;
    this.channel.setMethodCallHandler(null);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    GitHubChannel.tail = GitHubChannel.tail.then(async (): Promise<void> => {
      if (this.closed) {
        return;
      }
      try {
        let response: string | null = null;
        if (call.method === 'open' && typeof call.args === 'string' && isGitHubLogin(call.args)) {
          await this.context.openLink(call.args, { appLinkingOnly: false });
        } else if (call.method === 'read' && call.args === 'session') {
          const saved = await this.sessions.read();
          if (saved !== null) {
            response = util.TextDecoder.create('utf-8', { fatal: true }).decodeToString(saved);
          }
        } else if (call.method === 'save' && call.args instanceof Map &&
          call.args.size === 2 && call.argument('name') === 'session' && call.hasArgument('value')) {
          const text: string | null = call.argument('value');
          if (text !== null && typeof text !== 'string') {
            result.error('invalid', '', null);
            return;
          }
          await this.sessions.save(text === null ? null : ENCODER.encodeInto(text));
        } else {
          result.error('invalid', '', null);
          return;
        }
        if (!this.closed) {
          result.success(response);
        }
      } catch (error) {
        if (!this.closed) {
          result.error(call.method === 'open' ? 'browser' : 'storage', '', null);
        }
      }
    });
  }
}
