// Only call this AFTER Supabase Auth has verified this same bearer token.
// Cryptographic verification, expiry and session validity belong to Auth.
// Match the restrictive Data API policy in 20261229000700_github_sessions.
type Claims = Record<string, unknown>;

function object(value: unknown): value is Claims {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function githubOnly(metadata: unknown): boolean {
  if (!object(metadata)) return false;
  const providers = metadata.providers;
  // Accounts created by email can link GitHub. OAuth must be unambiguous.
  if (providers === undefined) return metadata.provider === 'github';
  return Array.isArray(providers) && providers.includes('github') &&
    providers.every((name) => name === 'github' || name === 'email');
}

export function verifiedGithubUser(token: string, user: unknown): string | null {
  if (!object(user) || typeof user.id !== 'string' || !user.id ||
      user.is_anonymous === true || !githubOnly(user.app_metadata)) return null;
  const parts = token.split('.');
  if (parts.length !== 3 || !parts[0] || !parts[2] || !/^[a-zA-Z0-9_-]+$/.test(parts[1])) return null;
  try {
    const base64 = parts[1].replace(/-/g, '+').replace(/_/g, '/');
    const data = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
    const claims: unknown = JSON.parse(new TextDecoder('utf-8', { fatal: true }).decode(data));
    if (!object(claims) || claims.sub !== user.id || claims.role !== 'authenticated' ||
        claims.client_id != null || (claims.is_anonymous ?? false) !== false ||
        !githubOnly(claims.app_metadata) || !Array.isArray(claims.amr) ||
        !claims.amr.some((item) => object(item) && item.method === 'oauth')) return null;
    return user.id;
  } catch {
    return null;
  }
}
