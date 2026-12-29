#include "harness_pipe.h"

#include <sddl.h>

#include <memory>

namespace onagents {
namespace {

constexpr int32_t kHello = 0x3148414f;  // "OAH1" in little endian.
constexpr DWORD kTimeoutMs = 8000;

struct Close {
  void operator()(HANDLE h) const { CloseHandle(h); }
};
using Guard = std::unique_ptr<void, Close>;

std::wstring UserSid(HANDLE process) {
  HANDLE raw = nullptr;
  if (!OpenProcessToken(process, TOKEN_QUERY, &raw)) return {};
  Guard token(raw);
  alignas(TOKEN_USER) BYTE info[sizeof(TOKEN_USER) + SECURITY_MAX_SID_SIZE];
  DWORD used = 0;
  if (!GetTokenInformation(token.get(), TokenUser, info, sizeof(info), &used)) {
    return {};
  }
  LPWSTR sid = nullptr;
  if (!ConvertSidToStringSidW(reinterpret_cast<TOKEN_USER*>(info)->User.Sid,
                              &sid)) {
    return {};
  }
  std::wstring result(sid);
  LocalFree(sid);
  return result;
}

std::wstring Image(HANDLE process) {
  std::wstring path(32768, L'\0');
  DWORD size = static_cast<DWORD>(path.size());
  if (!QueryFullProcessImageNameW(process, 0, path.data(), &size)) return {};
  path.resize(size);
  return path;
}

bool Authenticate(HANDLE pipe, const std::wstring& sid,
                  const std::wstring& host, DWORD* pid) {
  if (!GetNamedPipeServerProcessId(pipe, pid) || !*pid) return false;
  Guard peer(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, *pid));
  if (!peer || UserSid(peer.get()) != sid) return false;
  const auto image = Image(peer.get());
  return !image.empty() && CompareStringOrdinal(image.c_str(), -1,
                                                host.c_str(), -1, TRUE) == CSTR_EQUAL;
}

bool StartHost(const std::wstring& host, const std::wstring& directory) {
  STARTUPINFOW startup{};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process{};
  // No shell, PATH search, inherited login pipe or per-user arguments.
  if (!CreateProcessW(host.c_str(), nullptr, nullptr, nullptr, FALSE,
                      CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP,
                      nullptr, directory.c_str(), &startup, &process)) {
    return false;
  }
  CloseHandle(process.hThread);
  CloseHandle(process.hProcess);
  return true;
}

DWORD Remaining(ULONGLONG deadline) {
  const auto now = GetTickCount64();
  return deadline <= now ? 0 : static_cast<DWORD>(deadline - now);
}

bool Transfer(HANDLE pipe, const void* source, void* destination, DWORD length,
              ULONGLONG deadline) {
  Guard event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
  if (!event) return false;
  DWORD offset = 0;
  while (offset < length) {
    if (!Remaining(deadline)) return false;
    OVERLAPPED op{};
    op.hEvent = event.get();
    ResetEvent(event.get());
    DWORD n = 0;
    const auto started = source
        ? WriteFile(pipe, static_cast<const BYTE*>(source) + offset,
                    length - offset, &n, &op)
        : ReadFile(pipe, static_cast<BYTE*>(destination) + offset,
                   length - offset, &n, &op);
    if (!started && GetLastError() != ERROR_IO_PENDING) return false;
    if (!started && WaitForSingleObject(event.get(), Remaining(deadline)) !=
                        WAIT_OBJECT_0) {
      // Wait for cancellation before releasing either of the borrowed buffers.
      CancelIoEx(pipe, &op);
      GetOverlappedResult(pipe, &op, &n, TRUE);
      return false;
    }
    if (!GetOverlappedResult(pipe, &op, &n, TRUE) || n == 0 ||
        n > length - offset) return false;
    offset += n;
  }
  return true;
}

int32_t ErrorCode(int32_t status) {
  return status <= OA_MOBILE_INVALID && status >= OA_MOBILE_INTERNAL
             ? status
             : OA_MOBILE_INTERNAL;
}

}  // namespace

void HarnessPipe::Disconnect() {
  if (pipe_ != INVALID_HANDLE_VALUE) CloseHandle(pipe_);
  pipe_ = INVALID_HANDLE_VALUE;
  server_id_ = 0;
}

int32_t HarnessPipe::Connect(ULONGLONG deadline) {
  if (pipe_ != INVALID_HANDLE_VALUE) return 0;
  const auto image = Image(GetCurrentProcess());
  const auto last = image.rfind(L'\\');
  const auto sid = UserSid(GetCurrentProcess());
  if (last == std::wstring::npos || sid.empty()) return OA_MOBILE_INTERNAL;
  const auto folder = image.substr(0, last + 1);
  const auto host = folder + L"onagents-host.exe";
  const auto name = L"\\\\.\\pipe\\dev.looopmax.onagents.harness.v1." + sid;
  bool launched = false;
  while (Remaining(deadline) > 0) {
    const auto file = CreateFileW(
        name.c_str(), GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
        FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION,
        nullptr);
    if (file != INVALID_HANDLE_VALUE) {
      DWORD pid = 0;
      int32_t hello = 0;
      if (!Authenticate(file, sid, host, &pid) ||
          !Transfer(file, nullptr, &hello, sizeof(hello), deadline) ||
          hello != kHello) {
        CloseHandle(file);
        return ErrorCode(hello);
      }
      pipe_ = file;
      server_id_ = pid;
      return 0;
    }
    const DWORD error = GetLastError();
    if (error == ERROR_PIPE_BUSY) {
      WaitNamedPipeW(name.c_str(), 50);
    } else if (error == ERROR_FILE_NOT_FOUND) {
      if (!launched && !StartHost(host, folder)) return OA_MOBILE_INTERNAL;
      launched = true;
      Sleep(25);
    } else {
      return OA_MOBILE_INTERNAL;
    }
  }
  return OA_MOBILE_INTERNAL;
}

Response HarnessPipe::Exchange(const std::vector<uint8_t>& bytes) {
  if (bytes.empty() || bytes.size() > OA_MOBILE_MAX_COMMAND) {
    return {OA_MOBILE_INVALID, {}};
  }
  return Send(bytes);
}

Response HarnessPipe::Restart() { return Send({}); }

Response HarnessPipe::Send(const std::vector<uint8_t>& bytes) {
  const ULONGLONG deadline = GetTickCount64() + kTimeoutMs;
  const auto status = Connect(deadline);
  if (status != 0) return {status, {}};
  const uint32_t size = static_cast<uint32_t>(bytes.size());
  int32_t result = 0;
  if (!Transfer(pipe_, &size, nullptr, sizeof(size), deadline) ||
      !Transfer(pipe_, bytes.data(), nullptr, size, deadline) ||
      !Transfer(pipe_, nullptr, &result, sizeof(result), deadline)) {
    Disconnect();
    return {OA_MOBILE_INTERNAL, {}};
  }
  if (result < 0) return {ErrorCode(result), {}};
  if (result > OA_MOBILE_MAX_REPLY || ((result == 0) != bytes.empty())) {
    Disconnect();
    return {OA_MOBILE_INTERNAL, {}};
  }
  Response reply{0, std::vector<uint8_t>(static_cast<size_t>(result))};
  if (!Transfer(pipe_, nullptr, reply.bytes.data(), static_cast<DWORD>(result),
                deadline)) {
    Disconnect();
    return {OA_MOBILE_INTERNAL, {}};
  }
  return reply;
}

}  // namespace onagents
