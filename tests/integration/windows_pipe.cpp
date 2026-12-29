// Use only in an isolated Windows test profile (or a fresh WINEPREFIX).
#include "harness_pipe.h"

#include <cstdio>
#include <string>
#include <vector>

namespace {
const std::vector<uint8_t> sync_body{8, 3};
const std::vector<uint8_t> stop_body{8, 3, 18, 1, 115, 24, 12};

void Check(bool ok, const char* step) {
  if (!ok) {
    std::fprintf(stderr, "FAIL  %s\n", step);
    ExitProcess(1);
  }
  std::printf("PASS  %s\n", step);
  std::fflush(stdout);
}

bool Run(const wchar_t* program) {
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION child{};
  if (!CreateProcessW(program, nullptr, nullptr, nullptr, FALSE, 0, nullptr,
                      nullptr, &startup, &child)) return false;
  CloseHandle(child.hThread);
  DWORD status = 1;
  const auto finished = WaitForSingleObject(child.hProcess, 12000);
  if (finished == WAIT_OBJECT_0) GetExitCodeProcess(child.hProcess, &status);
  CloseHandle(child.hProcess);
  return finished == WAIT_OBJECT_0 && status == 0;
}
}  // namespace

int main() {
  onagents::HarnessPipe client;
  wchar_t path[32768]{};
  if (!GetModuleFileNameW(nullptr, path, 32768)) return 1;
  if (std::wstring(path).find(L"other.exe") != std::wstring::npos) {
    return client.Exchange(sync_body).status != 0 ? 0 : 1;
  }
  Check(client.Exchange({}).status == OA_MOBILE_INVALID &&
            client.Exchange(std::vector<uint8_t>(65537)).status == OA_MOBILE_INVALID &&
            client.ServerId() == 0,
        "invalid frames are rejected before connecting");
  const auto initial = client.Exchange(sync_body);
  if (initial.status != 0) std::fprintf(stderr, "status %ld\n", static_cast<long>(initial.status));
  Check(initial.status == 0 && initial.bytes.size() > 8 && initial.bytes[0] == 8 &&
            initial.bytes[1] == 3, "cold launch and v3 SYNC");
  const auto host = client.ServerId();
  Check(host && host != GetCurrentProcessId(), "the Rust owner is a different process");
  client.Disconnect();
  Check(Run(L"other.exe"), "a different executable cannot issue SYNC");
  auto next = client.Exchange(sync_body);
  Check(next.status == 0 && next.bytes == initial.bytes && client.ServerId() == host,
        "same owner reconnects after client disconnect and rejected peer");
  Check(client.Exchange(stop_body).bytes == std::vector<uint8_t>({8, 3, 32, 1}),
        "STOP returns an accepted receipt");
  client.Disconnect();
  Check(client.Exchange(sync_body).status == OA_MOBILE_STOPPED,
        "a new connection does not silently restart a stopped workspace");
  Check(client.Restart().status == 0 && client.Exchange(sync_body).bytes == initial.bytes,
        "explicit restart recovers the original SQLite workspace");
  return 0;
}
