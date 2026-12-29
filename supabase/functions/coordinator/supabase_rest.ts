export interface SupabaseRestOptions {
  supabaseUrl: string;
  serviceKey: string;
  fetchImpl?: typeof fetch;
}

export interface ActionResult {
  status: number;
  body: Record<string, unknown>;
}

export class SupabaseRestError extends Error {
  status: number;
  payload: unknown;

  constructor(status: number, payload: unknown) {
    super(`Store request failed (${status}): ${JSON.stringify(payload).slice(0, 400)}`);
    this.name = 'SupabaseRestError';
    this.status = status;
    this.payload = payload;
  }

  get code(): string | undefined {
    if (this.payload && typeof this.payload === 'object' && 'code' in this.payload) {
      const code = (this.payload as { code?: unknown }).code;
      return typeof code === 'string' ? code : undefined;
    }
    return undefined;
  }
}

export class SupabaseRest {
  private baseUrl: string;
  private serviceKey: string;
  private fetchImpl: typeof fetch;

  constructor(options: SupabaseRestOptions) {
    this.baseUrl = options.supabaseUrl.replace(/\/+$/, '');
    this.serviceKey = options.serviceKey;
    this.fetchImpl = options.fetchImpl ?? fetch;
  }

  private headers(extra?: Record<string, string>): Record<string, string> {
    return {
      apikey: this.serviceKey,
      Authorization: `Bearer ${this.serviceKey}`,
      'Content-Type': 'application/json',
      ...extra,
    };
  }

  async request<T>(method: string, path: string, body?: unknown, prefer?: string): Promise<T> {
    const headers = this.headers(prefer ? { Prefer: prefer } : undefined);
    const res = await this.fetchImpl(`${this.baseUrl}/rest/v1${path}`, {
      method,
      headers,
      redirect: 'error',
      signal: AbortSignal.timeout(15_000),
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    const text = await res.text();
    let parsed: unknown = null;
    if (text) {
      try {
        parsed = JSON.parse(text);
      } catch {
        parsed = { raw: text };
      }
    }
    if (!res.ok) throw new SupabaseRestError(res.status, parsed);
    return parsed as T;
  }

  get<T>(path: string): Promise<T> {
    return this.request<T>('GET', path);
  }

  post<T>(path: string, body: unknown, prefer?: string): Promise<T> {
    return this.request<T>('POST', path, body, prefer);
  }

  del(path: string): Promise<unknown> {
    return this.request('DELETE', path, undefined, 'return=minimal');
  }
}

export const UUID_RE = /^[0-9a-fA-F-]{36}$/;

export function isPlainObject(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null && !Array.isArray(value);
}

export function invalidInput(message: string): ActionResult {
  return { status: 400, body: { ok: false, code: 'INVALID_INPUT', message } };
}

export function failWith(status: number, code: string, message: string): ActionResult {
  return { status, body: { ok: false, code, message } };
}

export function isNonNegativeInt(value: unknown): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value >= 0;
}

export async function runStoreAction(fn: () => Promise<ActionResult>): Promise<ActionResult> {
  try {
    return await fn();
  } catch (err) {
    if (err instanceof SupabaseRestError) {
      return failWith(502, 'STORE_ERROR', 'database request failed');
    }
    return failWith(500, 'STORE_ERROR', 'internal relay/session store error');
  }
}
