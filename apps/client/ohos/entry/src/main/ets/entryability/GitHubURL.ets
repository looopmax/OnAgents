// Only accept the four parameters emitted by SupabaseAuth.authorization.
// The verifier and the callback code never cross this channel.
export function isGitHubLogin(value: string): boolean {
  if (value.length > 8192 || value.trim() !== value) {
    return false;
  }
  const halves = value.split('?');
  if (halves.length !== 2 ||
    !new RegExp('^https://[A-Za-z0-9.-]+/auth/v1/authorize$').test(halves[0])) {
    return false;
  }
  const parts = halves[1].split('&');
  return parts.length === 4 &&
    parts.includes('provider=github') &&
    parts.includes('redirect_to=http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback') &&
    parts.includes('code_challenge_method=s256') &&
    parts.some((item: string) => new RegExp('^code_challenge=[A-Za-z0-9_-]{43}$').test(item));
}
