// Headless test equivalent of foreground.c. Only this driver reads stdin,
// while the unmodified Windows Host sees the normal authenticated pipe.
#include "harness_pipe.h"

#include <fcntl.h>
#include <io.h>
#include <cstdio>

int main() {
  if (_setmode(_fileno(stdin), _O_BINARY) < 0 ||
      _setmode(_fileno(stdout), _O_BINARY) < 0) return 2;
  onagents::HarnessPipe port;
  uint8_t prefix[4]{};
  while (std::fread(prefix, 1, 4, stdin) == 4) {
    uint32_t size = 0;
    for (auto part : prefix) size = (size << 8) | part;
    if (size > OA_MOBILE_MAX_COMMAND) return 3;
    std::vector<uint8_t> reply;
    if (size == 0) {
      port.Disconnect();
    } else {
      std::vector<uint8_t> bytes(size);
      if (std::fread(bytes.data(), 1, size, stdin) != size) return 4;
      auto result = port.Exchange(bytes);
      if (result.status != 0) return 5;
      reply.swap(result.bytes);
    }
    for (int i = 0; i < 4; ++i) {
      prefix[i] = static_cast<uint8_t>(reply.size() >> (24 - 8 * i));
    }
    if (std::fwrite(prefix, 1, 4, stdout) != 4 ||
        (!reply.empty() && std::fwrite(reply.data(), 1, reply.size(), stdout) != reply.size()) ||
        std::fflush(stdout) != 0) return 6;
  }
  return 0;
}
