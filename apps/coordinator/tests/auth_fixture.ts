// Synthetic claims accepted only by our injected Supabase Auth test service.
export function userToken(id: string, patch: Record<string, unknown> = {}): string {
  const claims = {
    sub: id, role: 'authenticated', app_metadata: { provider: 'github' },
    amr: [{ method: 'oauth' }], ...patch,
  };
  return 'test.' + Buffer.from(JSON.stringify(claims)).toString('base64url') + '.test';
}

export function githubUser(id: string) {
  return { id, app_metadata: { provider: 'github' } };
}
