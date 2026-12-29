#include "session_store.h"

#include <windows.h>
#include <dpapi.h>
#include <shlobj.h>
#include <shellapi.h>

#include <algorithm>
#include <map>
#include <memory>
#include <vector>

namespace onagents {
namespace {

constexpr size_t kMaxSession = 65536;
constexpr DWORD kMaxStored = 2 * kMaxSession;

struct Close {
  void operator()(HANDLE h) const { CloseHandle(h); }
};
using File = std::unique_ptr<void, Close>;

struct LocalData {
  DATA_BLOB bytes{};
  ~LocalData() {
    if (bytes.pbData) {
      SecureZeroMemory(bytes.pbData, bytes.cbData);
      LocalFree(bytes.pbData);
    }
  }
};

bool Path(std::wstring* path) {
  PWSTR raw = nullptr;
  const auto result = SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &raw);
  if (FAILED(result) || !raw) {
    CoTaskMemFree(raw);
    return false;
  }
  std::wstring folder(raw);
  CoTaskMemFree(raw);
  folder += L"\\OnAgents";
  if (!CreateDirectoryW(folder.c_str(), nullptr) &&
      GetLastError() != ERROR_ALREADY_EXISTS) return false;
  const auto attributes = GetFileAttributesW(folder.c_str());
  if (attributes == INVALID_FILE_ATTRIBUTES ||
      !(attributes & FILE_ATTRIBUTE_DIRECTORY) ||
      (attributes & FILE_ATTRIBUTE_REPARSE_POINT)) return false;
  *path = folder + L"\\github-session.v1";
  return true;
}

bool IsBase64Url(char c) {
  return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
         (c >= '0' && c <= '9') || c == '-' || c == '_';
}

}  // namespace

bool ReadSession(std::optional<std::string>* value) {
  value->reset();
  std::wstring path;
  if (!Path(&path)) return false;
  const auto raw = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ,
                                nullptr, OPEN_EXISTING,
                                FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (raw == INVALID_HANDLE_VALUE) return GetLastError() == ERROR_FILE_NOT_FOUND;
  File file(raw);
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(file.get(), &info) ||
      (info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
      info.nFileSizeHigh || !info.nFileSizeLow || info.nFileSizeLow > kMaxStored) return false;
  std::vector<BYTE> contents(info.nFileSizeLow);
  DWORD count = 0;
  if (!ReadFile(file.get(), contents.data(), info.nFileSizeLow, &count, nullptr) ||
      count != info.nFileSizeLow) return false;
  DATA_BLOB input{count, contents.data()};
  LocalData output;
  if (!CryptUnprotectData(&input, nullptr, nullptr, nullptr, nullptr,
                          CRYPTPROTECT_UI_FORBIDDEN, &output.bytes) ||
      !output.bytes.cbData || output.bytes.cbData > kMaxSession) return false;
  value->emplace(reinterpret_cast<const char*>(output.bytes.pbData), output.bytes.cbData);
  return true;
}

bool SaveSession(const std::optional<std::string>& value) {
  std::wstring path;
  if (!Path(&path)) return false;
  if (!value) {
    return DeleteFileW(path.c_str()) || GetLastError() == ERROR_FILE_NOT_FOUND;
  }
  if (value->empty() || value->size() > kMaxSession) return false;
  DATA_BLOB input{static_cast<DWORD>(value->size()),
                  reinterpret_cast<BYTE*>(const_cast<char*>(value->data()))};
  LocalData encrypted;
  // User scope only. Protect before any file is opened for writing.
  if (!CryptProtectData(&input, L"OnAgents GitHub", nullptr, nullptr, nullptr,
                        CRYPTPROTECT_UI_FORBIDDEN, &encrypted.bytes) ||
      !encrypted.bytes.cbData || encrypted.bytes.cbData > kMaxStored) return false;
  const auto staging = path + L"." + std::to_wstring(GetCurrentProcessId()) +
                       L"." + std::to_wstring(GetTickCount64());
  const auto raw = CreateFileW(staging.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_NEW,
                               FILE_ATTRIBUTE_NORMAL, nullptr);
  if (raw == INVALID_HANDLE_VALUE) return false;
  File file(raw);
  DWORD count = 0;
  const bool ok = WriteFile(file.get(), encrypted.bytes.pbData,
                            encrypted.bytes.cbData, &count, nullptr) &&
                  count == encrypted.bytes.cbData && FlushFileBuffers(file.get());
  file.reset();
  if (ok && MoveFileExW(staging.c_str(), path.c_str(),
                        MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) return true;
  DeleteFileW(staging.c_str());
  return false;
}

bool IsGitHubLogin(const std::string& url) {
  // Accept only the shape emitted by SupabaseAuth.authorization(). The
  // public project can vary between builds. URL arguments remain ASCII.
  if (url.size() > 8192 || url.compare(0, 8, "https://") != 0) return false;
  const auto start = url.find('/', 8);
  const std::string route = "/auth/v1/authorize?";
  if (start == std::string::npos || start == 8 ||
      url.compare(start, route.size(), route) != 0) return false;
  for (size_t i = 8; i < start; ++i) {
    const auto c = url[i];
    if (!(IsBase64Url(c) || c == '.') || c == '_') return false;
  }
  std::map<std::string, std::string> params;
  auto pos = start + route.size();
  while (pos <= url.size()) {
    const auto end = url.find('&', pos);
    const auto key = url.find('=', pos);
    if (key == std::string::npos || key >= end) return false;
    if (!params.emplace(url.substr(pos, key - pos),
                        url.substr(key + 1, end - key - 1)).second) return false;
    if (end == std::string::npos) break;
    pos = end + 1;
  }
  if (params.size() != 4 || params["provider"] != "github" ||
      params["code_challenge_method"] != "s256" ||
      params["redirect_to"] != "http%3A%2F%2F127.0.0.1%3A53682%2Fauth%2Fcallback") return false;
  const auto& challenge = params["code_challenge"];
  return challenge.size() == 43 &&
         std::all_of(challenge.begin(), challenge.end(), IsBase64Url);
}

bool OpenGitHubLogin(const std::string& url) {
  if (!IsGitHubLogin(url)) return false;
  const std::wstring wide(url.begin(), url.end());
  return reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr, L"open", wide.c_str(),
                                                 nullptr, nullptr, SW_SHOWNORMAL)) > 32;
}

}  // namespace onagents
