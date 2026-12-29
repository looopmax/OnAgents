// Asset Store limits each secret. Write the inactive set of records first,
// then atomically switch the small head record. An interrupted rotation
// never combines the old refresh token with part of a new session.
const PART = 960;
const MAX_BYTES = 65536;
const HEAD = 2;

export interface ProtectedRecords {
  get(slot: number, index: number): Promise<Uint8Array | null>;
  put(slot: number, index: number, value: Uint8Array): Promise<void>;
  remove(slot: number): Promise<void>;
}

export class SessionStore {
  private readonly records: ProtectedRecords;

  constructor(records: ProtectedRecords) {
    this.records = records;
  }

  private async header(): Promise<Uint8Array | null> {
    const head = await this.records.get(HEAD, 0);
    if (head !== null && (head.length !== 5 || head[0] !== 1 || head[1] > 1)) {
      throw new Error('storage');
    }
    return head;
  }

  async read(): Promise<Uint8Array | null> {
    const head = await this.header();
    if (head === null) {
      return null;
    }
    const size = (head[2] << 16) | (head[3] << 8) | head[4];
    if (size < 1 || size > MAX_BYTES) {
      throw new Error('storage');
    }
    const value = new Uint8Array(size);
    for (let pos = 0; pos < size; pos += PART) {
      const chunk = await this.records.get(head[1], pos / PART);
      if (chunk === null || chunk.length !== Math.min(PART, size - pos)) {
        throw new Error('storage');
      }
      value.set(chunk, pos);
    }
    return value;
  }

  async save(value: Uint8Array | null): Promise<void> {
    if (value === null) {
      await this.records.remove(HEAD);
      await this.records.remove(0);
      await this.records.remove(1);
      return;
    }
    const size = value.length;
    if (size < 1 || size > MAX_BYTES) {
      throw new Error('invalid');
    }
    const previous = await this.header();
    const next = previous === null ? 0 : 1 - previous[1];
    await this.records.remove(next);
    for (let pos = 0; pos < size; pos += PART) {
      await this.records.put(next, pos / PART, value.slice(pos, pos + PART));
    }
    const head = new Uint8Array([1, next, size >>> 16, (size >>> 8) & 255, size & 255]);
    await this.records.put(HEAD, 0, head);
    await this.records.remove(1 - next);
  }
}
