// The process is run only inside the disposable test prefix.
#include "session_store.h"

#include <cstdio>

int main() {
  std::optional<std::string> item;
  if (!onagents::ReadSession(&item) || item.has_value()) return 1;
  const std::string large(4096, 'a');
  if (!onagents::SaveSession(large) || !onagents::ReadSession(&item) || item != large) return 2;
  if (!onagents::SaveSession("rotated") || onagents::SaveSession(std::string(65537, 'b')) ||
      !onagents::ReadSession(&item) || item != "rotated") return 3;
  if (!onagents::SaveSession(std::nullopt) || !onagents::SaveSession(std::nullopt) ||
      !onagents::ReadSession(&item) || item.has_value()) return 4;
  std::puts("PASS  per-user DPAPI session read, rotation, size limit, logout and second logout");
  const std::string valid =
      "https://unit.supabase.co/auth/v1/authorize?provider=github&redirect_to="
      "http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback&code_challenge=" +
      std::string(43, 'A') + "&code_challenge_method=s256";
  if (!onagents::IsGitHubLogin(valid) || onagents::IsGitHubLogin(valid + "&provider=github") ||
      onagents::IsGitHubLogin(valid + "#token")) return 5;
  for (const std::string item_name : {"https", "authorize", "github", "53682", "s256"}) {
    std::string bad(valid);
    bad.replace(bad.find(item_name), item_name.size(), "no");
    if (onagents::IsGitHubLogin(bad)) return 6;
  }
  std::puts("PASS  system browser limited to GitHub, S256 and the exact loopback return");
  return 0;
}
