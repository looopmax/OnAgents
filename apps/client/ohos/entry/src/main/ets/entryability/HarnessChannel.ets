import { BinaryMessenger, MethodCall, MethodCallHandler, MethodChannel, MethodResult } from '@ohos/flutter_ohos';
import * as bridge from 'libonagents_harness.so';
import { HarnessPort, HarnessQueue } from './HarnessQueue';

class NativePort implements HarnessPort {
  enter(directory: string): Promise<number> {
    return bridge.enter(directory);
  }

  exchange(owner: number, bytes: Uint8Array): Promise<number | Uint8Array> {
    return bridge.exchange(owner, bytes);
  }

  restart(owner: number): Promise<number> {
    return bridge.restart(owner);
  }

  leave(owner: number): Promise<number> {
    return bridge.leave(owner);
  }
}

function statusName(code: number): string {
  switch (code) {
    case -1: return 'invalid';
    case -2: return 'inactive';
    case -3: return 'stopped';
    case -4: return 'storage';
    default: return 'unavailable';
  }
}

export class HarnessChannel implements MethodCallHandler {
  private readonly queue: HarnessQueue = new HarnessQueue(new NativePort());
  private readonly channel: MethodChannel;
  private closed: boolean = false;

  constructor(messenger: BinaryMessenger) {
    this.channel = new MethodChannel(messenger, 'dev.looopmax.onagents/harness.v1');
    this.channel.setMethodCallHandler(this);
  }

  foreground(directory: string): void {
    if (!this.closed) {
      this.queue.foreground(directory);
    }
  }

  background(): void {
    this.queue.background();
  }

  detach(): void {
    this.closed = true;
    this.background();
    this.channel.setMethodCallHandler(null);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    let bytes: Uint8Array | null = null;
    if (call.method === 'exchange' && call.args instanceof Uint8Array) {
      bytes = call.args;
    } else if (call.method !== 'start' || call.args !== null) {
      result.error('invalid', '', null);
      return;
    }
    this.queue.request(bytes).then((value: number | Uint8Array): void => {
      if (this.closed) {
        return;
      }
      if (value instanceof Uint8Array) {
        result.success(value);
      } else if (value === 0 && bytes === null) {
        result.success(null);
      } else {
        result.error(statusName(value), '', null);
      }
    });
  }
}
