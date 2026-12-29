// All Ability generations share this queue. Calls on a detached generation
// can complete, but may never release a newer lease or deliver its reply.
export interface HarnessPort {
  enter(directory: string): Promise<number>;
  exchange(owner: number, bytes: Uint8Array): Promise<number | Uint8Array>;
  restart(owner: number): Promise<number>;
  leave(owner: number): Promise<number>;
}

export class HarnessQueue {
  private static tail: Promise<void> = Promise.resolve();
  private static active: HarnessQueue | null = null;
  private readonly native: HarnessPort;
  private generation: number = 0;
  private owner: number = 0;
  private count: number = 0;
  private directory: string = '';

  constructor(port: HarnessPort) {
    this.native = port;
  }

  private enqueue(task: () => Promise<number | Uint8Array>): Promise<number | Uint8Array> {
    const response = HarnessQueue.tail.then(task).catch((): number => -5);
    HarnessQueue.tail = response.then((): void => {});
    return response;
  }

  private current(version: number): boolean {
    return HarnessQueue.active === this && this.generation === version;
  }

  private async acquire(version: number): Promise<number> {
    if (!this.current(version)) {
      return -2;
    }
    const token = await this.native.enter(this.directory);
    if (!this.current(version)) {
      if (token > 0) {
        await this.native.leave(token);
      }
      return -2;
    }
    this.owner = token;
    return token;
  }

  foreground(directory: string): void {
    if (HarnessQueue.active === this) {
      return;
    }
    HarnessQueue.active?.background();
    HarnessQueue.active = this;
    this.directory = directory;
    const version = ++this.generation;
    this.enqueue(() => this.acquire(version));
  }

  background(): void {
    if (HarnessQueue.active !== this) {
      return;
    }
    HarnessQueue.active = null;
    ++this.generation;
    const old = this.owner;
    this.owner = 0;
    if (old > 0) {
      this.enqueue(() => this.native.leave(old));
    }
  }

  // Null is an explicit user restart. An empty byte buffer is never a restart.
  async request(bytes: Uint8Array | null): Promise<number | Uint8Array> {
    const version = this.generation;
    if (!this.current(version)) {
      return -2;
    }
    if (bytes !== null && (bytes.byteLength === 0 || bytes.byteLength > 65536)) {
      return -1;
    }
    if (this.count >= 16) {
      return -5;
    }
    ++this.count;
    const received = Date.now();
    const command = bytes === null ? null : bytes.slice();
    try {
      return await this.enqueue(async (): Promise<number | Uint8Array> => {
        if (!this.current(version)) {
          return -2;
        }
        if (Date.now() - received > 1500) {
          return -5;
        }
        if (this.owner <= 0) {
          const token = await this.acquire(version);
          if (token <= 0) {
            return token;
          }
        }
        const result = command === null ? await this.native.restart(this.owner) :
          await this.native.exchange(this.owner, command);
        return this.current(version) ? result : -2;
      });
    } finally {
      --this.count;
    }
  }
}
