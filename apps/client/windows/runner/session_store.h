#ifndef ONAGENTS_SESSION_STORE_H_
#define ONAGENTS_SESSION_STORE_H_

#include <optional>
#include <string>

namespace onagents {

// This API accepts only the client-owned JSON session. No caller can
// specify a path, choose a cipher, or pass storage operations to Rust.
bool ReadSession(std::optional<std::string>* value);
bool SaveSession(const std::optional<std::string>& value);
bool IsGitHubLogin(const std::string& url);
bool OpenGitHubLogin(const std::string& url);

}  // namespace onagents
#endif  // ONAGENTS_SESSION_STORE_H_
