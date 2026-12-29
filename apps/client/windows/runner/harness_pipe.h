#ifndef ONAGENTS_HARNESS_PIPE_H_
#define ONAGENTS_HARNESS_PIPE_H_

#include <windows.h>

#include <cstdint>
#include <string>
#include <vector>

#include "onagents_mobile.h"

namespace onagents {

struct Response {
  int32_t status;
  std::vector<uint8_t> bytes;
};

// Owned by the runner's serial I/O thread. No Flutter types or Credentials
// are sent over the pipe. A partial exchange is never replayed.
class HarnessPipe {
 public:
  HarnessPipe() = default;
  HarnessPipe(const HarnessPipe&) = delete;
  HarnessPipe& operator=(const HarnessPipe&) = delete;
  ~HarnessPipe() { Disconnect(); }

  Response Exchange(const std::vector<uint8_t>& bytes);
  Response Restart();
  void Disconnect();
  DWORD ServerId() const { return server_id_; }

 private:
  int32_t Connect(ULONGLONG deadline);
  Response Send(const std::vector<uint8_t>& bytes);
  HANDLE pipe_ = INVALID_HANDLE_VALUE;
  DWORD server_id_ = 0;
};

}  // namespace onagents
#endif  // ONAGENTS_HARNESS_PIPE_H_
