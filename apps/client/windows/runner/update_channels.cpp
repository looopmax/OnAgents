#include "update_channels.h"

#include <shellapi.h>
#include <shlobj.h>
#include <flutter/standard_method_codec.h>

#include <cctype>
#include <cstdint>
#include <cwchar>
#include <filesystem>
#include <string>
#include <system_error>
#include <vector>

#pragma comment(lib, "shell32.lib")
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "ole32.lib")

#ifndef ONAGENTS_VERSION_NAME
#define ONAGENTS_VERSION_NAME "0.0.0"
#endif

#ifndef ONAGENTS_VERSION_BUILD
#define ONAGENTS_VERSION_BUILD 0
#endif

namespace onagents {
namespace {
using Value = flutter::EncodableValue;

constexpr uintmax_t kMaxJobBytes = 65536;

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) return L"";
  int size = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, input.c_str(),
                                 static_cast<int>(input.size()), nullptr, 0);
  if (size <= 0) return L"";
  std::wstring out(static_cast<size_t>(size), L'\0');
  int written = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, input.c_str(),
                                    static_cast<int>(input.size()), out.data(),
                                    size);
  if (written != size) return L"";
  return out;
}

bool HasControlChars(const std::wstring& value) {
  for (wchar_t c : value) {
    if (c < 32 || c == 127) return true;
  }
  return false;
}

const std::string* AsString(const flutter::EncodableMap& map, const char* key) {
  const auto it = map.find(Value(key));
  if (it == map.end()) return nullptr;
  return std::get_if<std::string>(&it->second);
}

bool GetLocalAppData(std::wstring* out) {
  wchar_t env_buf[MAX_PATH];
  DWORD env_len = GetEnvironmentVariableW(L"LOCALAPPDATA", env_buf, MAX_PATH);
  if (env_len > 0 && env_len < MAX_PATH) {
    *out = env_buf;
    return true;
  }
  wchar_t* raw = nullptr;
  if (SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &raw) != S_OK ||
      raw == nullptr) {
    if (raw != nullptr) CoTaskMemFree(raw);
    return false;
  }
  *out = raw;
  CoTaskMemFree(raw);
  return !out->empty();
}

bool IsPathWithin(const std::wstring& path, const std::wstring& root) {
  std::wstring a = path;
  std::wstring b = root;
  while (!a.empty() && (a.back() == L'\\' || a.back() == L'/')) a.pop_back();
  while (!b.empty() && (b.back() == L'\\' || b.back() == L'/')) b.pop_back();
  if (a.size() <= b.size() || _wcsnicmp(a.c_str(), b.c_str(), b.size()) != 0) {
    return false;
  }
  return a[b.size()] == L'\\' || a[b.size()] == L'/';
}

std::wstring ExeDir() {
  std::vector<wchar_t> buf(MAX_PATH);
  while (buf.size() <= 32768) {
    DWORD len = GetModuleFileNameW(nullptr, buf.data(),
                                   static_cast<DWORD>(buf.size()));
    if (len == 0) return L"";
    if (len < buf.size() - 1) {
      std::filesystem::path p(std::wstring(buf.data(), len));
      std::error_code ec;
      std::filesystem::path canon = std::filesystem::weakly_canonical(p, ec);
      return (ec ? p : canon).parent_path().wstring();
    }
    buf.resize(buf.size() * 2);
  }
  return L"";
}

bool IsInnoInstall(const std::wstring& exe_dir) {
  HKEY key = nullptr;
  if (RegOpenKeyExW(
          HKEY_CURRENT_USER,
          L"Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\OnAgents_is1",
          0, KEY_READ, &key) != ERROR_SUCCESS) {
    return false;
  }
  wchar_t location[1024] = {0};
  DWORD bytes = sizeof(location);
  DWORD type = 0;
  LSTATUS status = RegQueryValueExW(key, L"InstallLocation", nullptr, &type,
                                    reinterpret_cast<LPBYTE>(location), &bytes);
  RegCloseKey(key);
  if (status != ERROR_SUCCESS || type != REG_SZ || location[0] == L'\0') {
    return false;
  }
  std::error_code ec;
  std::filesystem::path loc(location);
  std::filesystem::path install = std::filesystem::weakly_canonical(loc, ec);
  if (ec) install = loc;
  return IsPathWithin(exe_dir, install.wstring());
}

bool IsValidHttpsUrl(const std::string& raw) {
  if (raw.size() < 9 || raw.size() > 16384) return false;
  for (unsigned char c : raw) {
    if (c <= 32 || c == 127) return false;
  }
  std::string prefix = raw.substr(0, 8);
  for (char& c : prefix) c = static_cast<char>(tolower(static_cast<unsigned char>(c)));
  if (prefix != "https://") return false;
  const size_t host_start = 8;
  size_t host_end = raw.find_first_of("/?#", host_start);
  if (host_end == std::string::npos) host_end = raw.size();
  return host_end > host_start;
}

std::string JsonExtractString(const std::string& text, const char* field) {
  const std::string needle = std::string("\"") + field + "\"";
  size_t pos = text.find(needle);
  if (pos == std::string::npos) return "";
  pos = text.find(':', pos + needle.size());
  if (pos == std::string::npos) return "";
  ++pos;
  while (pos < text.size() && (text[pos] == ' ' || text[pos] == '\t' ||
                              text[pos] == '\r' || text[pos] == '\n')) {
    ++pos;
  }
  if (pos >= text.size() || text[pos] != '"') return "";
  ++pos;
  std::string out;
  while (pos < text.size()) {
    char c = text[pos++];
    if (c == '"') return out;
    if (c == '\\') {
      if (pos >= text.size()) return "";
      char esc = text[pos++];
      switch (esc) {
        case '"': out.push_back('"'); break;
        case '\\': out.push_back('\\'); break;
        case '/': out.push_back('/'); break;
        default: return "";
      }
    } else {
      if (static_cast<unsigned char>(c) < 0x20) return "";
      out.push_back(c);
    }
  }
  return "";
}

}  // namespace

UpdateChannels::UpdateChannels(HWND window, flutter::BinaryMessenger* messenger)
    : window_(window),
      channel_(messenger, "dev.looopmax.onagents/update.v1",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler(
      [this](const flutter::MethodCall<Value>& call, Result result) {
        Handle(call, std::move(result));
      });
}

UpdateChannels::~UpdateChannels() {
  channel_.SetMethodCallHandler(nullptr);
}

void UpdateChannels::Handle(const flutter::MethodCall<Value>& call,
                            Result result) {
  const std::string& method = call.method_name();
  const Value* args = call.arguments();
  if (method == "info") {
    std::wstring dir = ExeDir();
    flutter::EncodableMap info = {
        {Value("version"), Value(ONAGENTS_VERSION_NAME)},
        {Value("build"), Value(int64_t(ONAGENTS_VERSION_BUILD))},
        {Value("installKind"), Value(IsInnoInstall(dir) ? "winInno" : "winPortable")},
        {Value("supportedAbis"), Value(flutter::EncodableList())},
        {Value("certificateSha256"), Value(nullptr)},
    };
    result->Success(Value(std::move(info)));
    return;
  }
  if (method == "openExternalUrl") {
    const std::string* raw = args != nullptr ? std::get_if<std::string>(args) : nullptr;
    if (raw == nullptr || !IsValidHttpsUrl(*raw)) {
      result->Success(Value(false));
      return;
    }
    std::wstring wide = Utf8ToWide(*raw);
    if (wide.empty()) {
      result->Success(Value(false));
      return;
    }
    HINSTANCE opened = ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr,
                                     nullptr, SW_SHOWNORMAL);
    result->Success(Value(reinterpret_cast<INT_PTR>(opened) > 32));
    return;
  }
  if (method == "openPath") {
    const std::string* raw = args != nullptr ? std::get_if<std::string>(args) : nullptr;
    if (raw == nullptr || raw->empty() || raw->size() > 32768) {
      result->Success(Value(false));
      return;
    }
    std::wstring wide = Utf8ToWide(*raw);
    if (wide.empty() || HasControlChars(wide) || wide.find(L'"') != std::wstring::npos) {
      result->Success(Value(false));
      return;
    }
    std::error_code ec;
    std::filesystem::path path(wide);
    bool exists = std::filesystem::exists(path, ec);
    if (!exists || ec) {
      result->Success(Value(false));
      return;
    }
    ec.clear();
    bool is_dir = std::filesystem::is_directory(path, ec);
    if (is_dir) {
      HINSTANCE opened = ShellExecuteW(nullptr, L"open", wide.c_str(), nullptr,
                                       nullptr, SW_SHOWNORMAL);
      result->Success(Value(reinterpret_cast<INT_PTR>(opened) > 32));
      return;
    }
    std::wstring params = L"/select,\"" + wide + L"\"";
    HINSTANCE opened = ShellExecuteW(nullptr, L"open", L"explorer.exe",
                                     params.c_str(), nullptr, SW_SHOWNORMAL);
    result->Success(Value(reinterpret_cast<INT_PTR>(opened) > 32));
    return;
  }
  if (method == "launchHelperAndExit") {
    const auto* values = args != nullptr ? std::get_if<flutter::EncodableMap>(args) : nullptr;
    if (values == nullptr) {
      result->Error("invalid", "arguments required");
      return;
    }
    const std::string* raw_helper = AsString(*values, "helperPath");
    const std::string* raw_job = AsString(*values, "jobPath");
    if (raw_helper == nullptr || raw_job == nullptr) {
      result->Error("invalid", "helperPath and jobPath are required");
      return;
    }
    std::wstring helper_w = Utf8ToWide(*raw_helper);
    std::wstring job_w = Utf8ToWide(*raw_job);
    std::wstring expected = ExpectedHelperPath();
    std::error_code ec;
    std::filesystem::path helper_norm = std::filesystem::weakly_canonical(helper_w, ec);
    if (helper_w.empty() || expected.empty() ||
        _wcsicmp(helper_norm.wstring().c_str(), expected.c_str()) != 0 ||
        helper_w.find(L'"') != std::wstring::npos) {
      result->Error("invalid", "invalid helper path");
      return;
    }
    std::wstring canonical_job;
    if (!ValidateJobPath(job_w, &canonical_job)) {
      result->Error("invalid", "invalid job path");
      return;
    }
    if (!SpawnHelper(expected, canonical_job)) {
      result->Error("spawn", "failed to start updater helper");
      return;
    }
    suppress_auto_exit_install_ = true;
    result->Success(Value(nullptr));
    if (window_ != nullptr) {
      ShowWindow(window_, SW_HIDE);
    }
    PostQuitMessage(0);
    return;
  }
  result->NotImplemented();
}

std::wstring UpdateChannels::ExpectedHelperPath() const {
  std::wstring dir = ExeDir();
  if (dir.empty()) return L"";
  return std::filesystem::path(dir).append(L"onagents-updater.exe").wstring();
}

bool UpdateChannels::ValidateJobPath(const std::wstring& path,
                                     std::wstring* canonical_out) const {
  if (path.empty() || HasControlChars(path) ||
      path.find(L'"') != std::wstring::npos) {
    return false;
  }
  std::filesystem::path p(path);
  if (!p.is_absolute()) return false;
  std::error_code ec;
  bool regular = std::filesystem::is_regular_file(p, ec);
  if (!regular || ec) return false;
  uintmax_t size = std::filesystem::file_size(p, ec);
  if (ec || size == 0 || size > kMaxJobBytes) return false;

  std::wstring local_app_data;
  if (!GetLocalAppData(&local_app_data)) return false;
  std::filesystem::path canon_job = std::filesystem::canonical(p, ec);
  if (ec) return false;
  std::filesystem::path canon_root = std::filesystem::canonical(local_app_data, ec);
  if (ec) return false;
  if (!IsPathWithin(canon_job.wstring(), canon_root.wstring())) return false;
  if (canonical_out != nullptr) *canonical_out = canon_job.wstring();
  return true;
}

bool UpdateChannels::SpawnHelper(const std::wstring& helper_path,
                                 const std::wstring& job_path) const {
  std::wstring command = L"\"" + helper_path + L"\" --job \"" + job_path + L"\"";
  std::vector<wchar_t> mutable_cmd(command.begin(), command.end());
  mutable_cmd.push_back(L'\0');
  STARTUPINFOW si{};
  si.cb = sizeof(si);
  PROCESS_INFORMATION pi{};
  BOOL ok = CreateProcessW(helper_path.c_str(), mutable_cmd.data(), nullptr,
                           nullptr, FALSE, DETACHED_PROCESS | CREATE_UNICODE_ENVIRONMENT,
                           nullptr, nullptr, &si, &pi);
  if (!ok) return false;
  CloseHandle(pi.hProcess);
  CloseHandle(pi.hThread);
  return true;
}

void UpdateChannels::TryLaunchReadyInstall() {
  if (suppress_auto_exit_install_ || ready_install_attempted_) return;
  ready_install_attempted_ = true;
  std::wstring local_app_data;
  if (!GetLocalAppData(&local_app_data)) return;
  std::filesystem::path updates_root =
      std::filesystem::path(local_app_data) / L"OnAgents" / L"updates";
  std::filesystem::path ready_path = updates_root / L"ready-install.json";
  std::error_code ec;
  if (!std::filesystem::is_regular_file(ready_path, ec) || ec) return;
  uintmax_t size = std::filesystem::file_size(ready_path, ec);
  if (ec || size == 0 || size > kMaxJobBytes) return;

  std::string content(static_cast<size_t>(size), '\0');
  HANDLE file = CreateFileW(ready_path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                            nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  DWORD read = 0;
  BOOL ok = ReadFile(file, content.data(), static_cast<DWORD>(content.size()), &read, nullptr);
  CloseHandle(file);
  if (!ok) return;
  content.resize(read);

  std::string job_field = JsonExtractString(content, "jobPath");
  if (job_field.empty()) return;
  std::string helper_field = JsonExtractString(content, "helperPath");
  if (!helper_field.empty() && helper_field.find_first_not_of(" \t\r\n") != std::string::npos) {
    std::wstring helper_w = Utf8ToWide(helper_field);
    std::wstring expected = ExpectedHelperPath();
    if (helper_w.empty() || expected.empty()) return;
    std::filesystem::path norm = std::filesystem::weakly_canonical(helper_w, ec);
    if (_wcsicmp(norm.wstring().c_str(), expected.c_str()) != 0) return;
  }

  std::wstring canonical_job;
  if (!ValidateJobPath(Utf8ToWide(job_field), &canonical_job)) return;
  std::wstring helper = ExpectedHelperPath();
  if (helper.empty()) return;
  if (!std::filesystem::is_regular_file(helper, ec) || ec) return;
  SpawnHelper(helper, canonical_job);
}

}  // namespace onagents
