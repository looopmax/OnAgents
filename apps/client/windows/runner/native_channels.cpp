#include "native_channels.h"

#include <flutter/standard_method_codec.h>

#include <condition_variable>
#include <deque>
#include <functional>
#include <mutex>
#include <thread>
#include <utility>

#include "harness_pipe.h"
#include "session_store.h"

namespace onagents {
namespace {
using Value = flutter::EncodableValue;
using Bytes = std::vector<uint8_t>;

struct Answer {
  const char* error;
  Value value;
};
using Operation = std::function<Answer(HarnessPipe&)>;

Answer Reply(Response response) {
  switch (response.status) {
    case 0:
      return {nullptr, response.bytes.empty() ? Value() : Value(std::move(response.bytes))};
    case OA_MOBILE_INVALID: return {"invalid", Value()};
    case OA_MOBILE_STOPPED: return {"stopped", Value()};
    case OA_MOBILE_INACTIVE: return {"inactive", Value()};
    case OA_MOBILE_STORAGE: return {"storage", Value()};
    default: return {"unavailable", Value()};
  }
}

Operation Harness(const std::string& name, const Value* args) {
  if (name == "start" && (!args || args->IsNull())) {
    return [](HarnessPipe& pipe) { return Reply(pipe.Restart()); };
  }
  if (name == "exchange" && args) {
    const auto* data = std::get_if<Bytes>(args);
    if (data && !data->empty() && data->size() <= OA_MOBILE_MAX_COMMAND) {
      return [bytes = *data](HarnessPipe& pipe) { return Reply(pipe.Exchange(bytes)); };
    }
  }
  return {};
}

Operation Login(const std::string& name, const Value* args) {
  if (!args) return {};
  if (name == "read") {
    const auto* key = std::get_if<std::string>(args);
    if (!key || *key != "session") return {};
    return [](HarnessPipe&) -> Answer {
      std::optional<std::string> text;
      if (!ReadSession(&text)) return {"storage", Value()};
      return {nullptr, text ? Value(std::move(*text)) : Value()};
    };
  }
  if (name == "save") {
    const auto* values = std::get_if<flutter::EncodableMap>(args);
    if (!values || values->size() != 2) return {};
    const auto key = values->find(Value("name"));
    const auto data = values->find(Value("value"));
    if (key == values->end() || data == values->end()) return {};
    const auto* label = std::get_if<std::string>(&key->second);
    if (!label || *label != "session") return {};
    std::optional<std::string> text;
    if (!data->second.IsNull()) {
      const auto* s = std::get_if<std::string>(&data->second);
      if (!s || s->size() > 65536 || s->empty()) return {};
      text = *s;
    }
    return [text = std::move(text)](HarnessPipe&) -> Answer {
      return {SaveSession(text) ? nullptr : "storage", Value()};
    };
  }
  if (name == "open") {
    const auto* url = std::get_if<std::string>(args);
    if (!url || !IsGitHubLogin(*url)) return {};
    return [target = *url](HarnessPipe&) -> Answer {
      return {OpenGitHubLogin(target) ? nullptr : "browser", Value()};
    };
  }
  return {};
}
}  // namespace

struct NativeChannels::Worker {
  struct Request {
    uint64_t id;
    ULONGLONG queued;
    Operation run;
  };
  explicit Worker(HWND hwnd) : window(hwnd) {}
  HWND window;
  std::mutex mutex;
  std::condition_variable available;
  std::deque<Request> requests;
  std::deque<std::pair<uint64_t, Answer>> results;

  void Run() {
    const auto status = CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
    HarnessPipe pipe;
    while (true) {
      Request request;
      {
        std::unique_lock<std::mutex> lock(mutex);
        available.wait(lock, [this]() { return !window || !requests.empty(); });
        if (!window) break;
        request = std::move(requests.front());
        requests.pop_front();
      }
      // Leave the full I/O budget inside Flutter's ten-second timeout.
      auto answer = GetTickCount64() - request.queued > 1500
                        ? Answer{"unavailable", Value()}
                        : request.run(pipe);
      std::lock_guard<std::mutex> lock(mutex);
      if (!window) break;
      results.emplace_back(request.id, std::move(answer));
      PostMessageW(window, kResultsReady, 0, 0);
    }
    if (SUCCEEDED(status)) CoUninitialize();
  }
};

NativeChannels::NativeChannels(HWND window, flutter::BinaryMessenger* messenger)
    : harness_(messenger, "dev.looopmax.onagents/harness.v1",
               &flutter::StandardMethodCodec::GetInstance()),
      github_(messenger, "dev.looopmax.onagents/github.v1",
              &flutter::StandardMethodCodec::GetInstance()),
      worker_(std::make_shared<Worker>(window)) {
  harness_.SetMethodCallHandler([this](const auto& call, Result result) {
    Dispatch(false, call, std::move(result));
  });
  github_.SetMethodCallHandler([this](const auto& call, Result result) {
    Dispatch(true, call, std::move(result));
  });
  // No I/O callback retains the window or the engine. After detachment,
  // a blocked call can finish without delaying window destruction.
  std::thread([state = worker_]() { state->Run(); }).detach();
}

NativeChannels::~NativeChannels() {
  harness_.SetMethodCallHandler(nullptr);
  github_.SetMethodCallHandler(nullptr);
  {
    std::lock_guard<std::mutex> lock(worker_->mutex);
    worker_->window = nullptr;
    worker_->requests.clear();
    worker_->results.clear();
  }
  worker_->available.notify_one();
  for (auto& entry : pending_) entry.second->Error("inactive");
}

void NativeChannels::Dispatch(bool auth, const flutter::MethodCall<Value>& call,
                              Result result) {
  if (pending_.size() >= 16) return result->Error("unavailable");
  auto run = auth ? Login(call.method_name(), call.arguments())
                  : Harness(call.method_name(), call.arguments());
  if (!run) return result->Error("invalid");
  const auto id = ++next_;
  pending_.emplace(id, std::move(result));
  {
    std::lock_guard<std::mutex> lock(worker_->mutex);
    worker_->requests.push_back({id, GetTickCount64(), std::move(run)});
  }
  worker_->available.notify_one();
}

void NativeChannels::Deliver() {
  decltype(worker_->results) ready;
  {
    std::lock_guard<std::mutex> lock(worker_->mutex);
    ready.swap(worker_->results);
  }
  for (auto& [id, answer] : ready) {
    auto entry = pending_.extract(id);
    if (entry.empty()) continue;
    if (answer.error) {
      entry.mapped()->Error(answer.error);
    } else {
      entry.mapped()->Success(answer.value);
    }
  }
}

}  // namespace onagents
