import { coordinatorBuild } from './release.ts';
import { verifiedGithubUser } from './github.ts';
import type { GroupStore } from './store.ts';
import { CoordinatorService } from './service.ts';
import { RelayChannel } from './relay.ts';
import { SessionSync } from './session_sync.ts';
import { SupabaseRest } from './supabase_rest.ts';

export interface HttpOptions {
  store: GroupStore;
  supabaseUrl: string;
  serviceKey: string;
  fetchImpl?: typeof fetch;
}

const CORS_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

function jsonResponse(status: number, body: Record<string, unknown>): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  });
}

export function extractClientIp(headers: Headers): string {
  const forwarded = headers.get('x-forwarded-for') ?? '';
  const first = forwarded.split(',')[0]?.trim() ?? '';
  const candidate = first || (headers.get('cf-connecting-ip') ?? '').trim() || (headers.get('x-real-ip') ?? '').trim();
  if (/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.test(candidate)) {
    const parts = candidate.split('.').map(Number);
    if (parts.every((n) => n >= 0 && n <= 255)) return candidate;
    return '';
  }
  if (candidate.length >= 2 && candidate.length <= 45 && candidate.includes(':') && /^[0-9a-fA-F:]+$/.test(candidate)) {
    return candidate;
  }
  return '';
}

export function createHttpHandler(options: HttpOptions): (req: Request) => Promise<Response> {
  const baseUrl = options.supabaseUrl.replace(/\/+$/, '');
  const service = new CoordinatorService({ store: options.store });
  const fetchImpl = options.fetchImpl ?? fetch;
  const rest = new SupabaseRest({ supabaseUrl: baseUrl, serviceKey: options.serviceKey, fetchImpl });
  const relay = new RelayChannel(rest);
  const sessionSync = new SessionSync(rest);

  return async (req: Request): Promise<Response> => {
    if (req.method === 'OPTIONS') return new Response(null, { status: 204, headers: CORS_HEADERS });

    const url = new URL(req.url);
    if (req.method === 'GET' && (url.pathname.endsWith('/health') || url.pathname === '/')) {
      return jsonResponse(200, { ok: true, service: 'onagents-coordinator', build: coordinatorBuild });
    }
    if (req.method !== 'POST') {
      return jsonResponse(405, { ok: false, code: 'METHOD_NOT_ALLOWED', message: 'use POST' });
    }

    const authHeader = req.headers.get('Authorization') ?? '';
    const token = authHeader.startsWith('Bearer ') ? authHeader.slice(7).trim() : '';
    if (!token || token.length > 32768 || /\s/.test(token)) {
      return jsonResponse(401, { ok: false, code: 'UNAUTHORIZED', message: 'missing Bearer token' });
    }

    let body: Record<string, unknown>;
    try {
      const parsed = await req.json();
      if (!parsed || typeof parsed !== 'object' || Array.isArray(parsed)) throw new Error('object expected');
      body = parsed as Record<string, unknown>;
    } catch {
      return jsonResponse(400, { ok: false, code: 'INVALID_JSON', message: 'request body must be a JSON object' });
    }

    const isService = token === options.serviceKey;
    let userId = '';

    if (isService) {
      userId = typeof body.user_id === 'string' ? body.user_id : '';
      if (!userId && body.action !== 'sweep') {
        return jsonResponse(400, { ok: false, code: 'INVALID_INPUT', message: 'user_id is required for service-role calls other than sweep' });
      }
    } else {
      try {
        const res = await fetchImpl(`${baseUrl}/auth/v1/user`, {
          method: 'GET', redirect: 'error',
          headers: { apikey: options.serviceKey, Authorization: `Bearer ${token}` },
          signal: AbortSignal.timeout(10_000),
        });
        if (!res.ok) {
          return jsonResponse(401, { ok: false, code: 'INVALID_TOKEN', message: 'Supabase user JWT verification failed' });
        }
        const verified = verifiedGithubUser(token, await res.json());
        if (!verified) {
          return jsonResponse(403, { ok: false, code: 'GITHUB_REQUIRED', message: 'GitHub OAuth session required' });
        }
        const active = await fetchImpl(`${baseUrl}/rest/v1/rpc/onagents_github_session`, {
          method: 'POST', redirect: 'error', body: '{}',
          headers: { apikey: options.serviceKey, Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
          signal: AbortSignal.timeout(10_000),
        });
        if (!active.ok) return jsonResponse(503, { ok: false, code: 'AUTH_UNAVAILABLE', message: 'could not confirm session status' });
        if (await active.json() !== true) return jsonResponse(403, { ok: false, code: 'SESSION_RETIRED', message: 'session retired by account owner' });
        userId = verified;
      } catch {
        return jsonResponse(503, { ok: false, code: 'AUTH_UNAVAILABLE', message: 'could not reach Supabase Auth to verify token' });
      }
    }

    if (body.action === 'net.whoami') {
      return jsonResponse(200, {
        ok: true,
        public_ip: extractClientIp(req.headers),
        server_time: Math.floor(Date.now() / 1000),
      });
    }

    if (body.action === 'relay.push') {
      const result = await relay.push(userId, body);
      return jsonResponse(result.status, result.body);
    }
    if (body.action === 'relay.pull') {
      const result = await relay.pull(userId, body);
      return jsonResponse(result.status, result.body);
    }
    if (body.action === 'session.push') {
      const result = await sessionSync.push(userId, body);
      return jsonResponse(result.status, result.body);
    }
    if (body.action === 'session.pull') {
      const result = await sessionSync.pull(userId, body);
      return jsonResponse(result.status, result.body);
    }

    const result = await service.handle(userId, body, isService);
    return jsonResponse(result.status, result.body);
  };
}
