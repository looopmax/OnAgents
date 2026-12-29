import { createHttpHandler } from './http.ts';
import { HttpGroupStore } from './store.ts';

type EnvReader = (name: string) => string | undefined;

const globalObj = globalThis as Record<string, unknown>;
const denoGlobal = globalObj.Deno as { env?: { get: (k: string) => string | undefined }; serve?: (h: (req: Request) => Promise<Response>) => unknown } | undefined;
const processGlobal = globalObj.process as { env?: Record<string, string | undefined> } | undefined;

const readEnv: EnvReader = (name) => denoGlobal?.env?.get(name) ?? processGlobal?.env?.[name];

const supabaseUrl = readEnv('SUPABASE_URL') ?? 'http://127.0.0.1:54321';
const serviceKey = readEnv('SUPABASE_SERVICE_ROLE_KEY') ?? '';

const store = new HttpGroupStore({ supabaseUrl, serviceKey });
const handler = createHttpHandler({ store, supabaseUrl, serviceKey });

if (denoGlobal?.serve) {
  denoGlobal.serve(handler);
}

export default { fetch: handler };
