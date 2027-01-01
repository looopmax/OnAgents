// Only call this AFTER Supabase Auth has verified this same bearer token.
// Cryptographic verification, expiry and session validity belong to Auth.
// Match the restrictive Data API policy in 20270101000200_apple_sessions.
type Claims = Record<string, unknown>;

function object(value: unknown): value is Claims {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function hasProvider(metadata: unknown, provider: 'github' | 'email' | 'apple'): boolean {
  if (!object(metadata)) return false;
  const providers = metadata.providers;
  // Accounts created by email can link GitHub. OAuth must be unambiguous.
  if (providers === undefined) return metadata.provider === provider;
  return Array.isArray(providers) && providers.includes(provider) &&
    providers.every((name) => name === 'github' || name === 'email' || name === 'apple');
}

export function verifiedGithubUser(token: string, user: unknown): string | null {
  if (!object(user) || typeof user.id !== 'string' || !user.id ||
      user.is_anonymous === true) return null;
  const parts = token.split('.');
  if (parts.length !== 3 || !parts[0] || !parts[2] || !/^[a-zA-Z0-9_-]+$/.test(parts[1])) return null;
  try {
    const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const data = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
    const claims: unknown = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(data));
    if (!object(claims) || claims.sub !== user.id || claims.role !== 'authenticated' ||
        claims.client_id != null || (claims.is_anonymous ?? false) !== false ||
        !Array.isArray(claims.amr)) return null;
    const providers = [claims.app_metadata, user.app_metadata];
    for (const method of claims.amr) {
      if (!object(method)) continue;
      if (method.method === 'oauth' && providers.every(p => hasProvider(p, 'github'))) return user.id;
      if (method.method === 'oauth' && providers.every(p => hasProvider(p, 'apple'))) return user.id;
      if (method.method === 'password' && providers.every(p => hasProvider(p, 'email')) &&
          typeof user.email === 'string' && user.email && user.email === claims.email &&
          typeof user.email_confirmed_at === 'string' && user.email_confirmed_at) return user.id;
    }
    return null;
  } catch {
    return null;
  }
}
