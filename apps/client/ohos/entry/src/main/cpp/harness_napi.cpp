// Rust owns the workspace. Only copied command bytes and an opaque lease
// cross this boundary. All four blocking calls run off the platform thread.
#ifdef ONAGENTS_NODE_TEST
#include <node_api.h>
#else
#include <napi/native_api.h>
#endif

#include <atomic>
#include <cstdint>
#include <cstring>
#include <memory>
#include <new>

#include "onagents_mobile.h"

namespace {
enum class Kind { Enter, Exchange, Restart, Leave };
constexpr int64_t kMaxOwner = 9007199254740991LL;
constexpr unsigned kJobLimit = 16;
std::atomic<unsigned> pending{0};

struct Job {
  explicit Job(Kind op) : kind(op) { ++pending; }
  ~Job() { --pending; }

  const Kind kind;
  int64_t owner = 0;
  std::unique_ptr<uint8_t[]> input;
  size_t length = 0;
  std::unique_ptr<uint8_t[]> output;
  int64_t status = OA_MOBILE_INTERNAL;
  napi_async_work work = nullptr;
  napi_deferred deferred = nullptr;
};

bool ReadInput(napi_env env, Job& job, napi_value* args) {
  if (job.kind == Kind::Enter) {
    if (napi_get_value_string_utf8(env, args[0], nullptr, 0, &job.length) != napi_ok ||
        !job.length || job.length > OA_MOBILE_MAX_PATH) return false;
    job.input.reset(new (std::nothrow) uint8_t[job.length + 1]);
    size_t copied = 0;
    return job.input &&
        napi_get_value_string_utf8(env, args[0], reinterpret_cast<char*>(job.input.get()),
                                   job.length + 1, &copied) == napi_ok &&
        copied == job.length && !std::memchr(job.input.get(), 0, copied);
  }
  double owner = 0;
  if (napi_get_value_double(env, args[0], &owner) != napi_ok ||
      !(owner >= 1 && owner <= kMaxOwner) || static_cast<int64_t>(owner) != owner) return false;
  job.owner = static_cast<int64_t>(owner);
  if (job.kind != Kind::Exchange) return true;
  napi_typedarray_type type;
  void* data = nullptr;
  napi_value buffer;
  size_t offset = 0;
  bool typed = false;
  if (napi_is_typedarray(env, args[1], &typed) != napi_ok || !typed ||
      napi_get_typedarray_info(env, args[1], &type, &job.length, &data, &buffer, &offset) != napi_ok ||
      type != napi_uint8_array || !data || !job.length || job.length > OA_MOBILE_MAX_COMMAND) {
    return false;
  }
  job.input.reset(new (std::nothrow) uint8_t[job.length]);
  if (!job.input) return false;
  std::memcpy(job.input.get(), data, job.length);
  return true;
}

void Execute(napi_env, void* opaque) {
  auto& job = *static_cast<Job*>(opaque);
  switch (job.kind) {
    case Kind::Enter:
      job.status = oa_mobile_v1_enter(job.input.get(), job.length);
      break;
    case Kind::Leave:
      job.status = oa_mobile_v1_leave(job.owner);
      break;
    case Kind::Restart:
      job.status = oa_mobile_v1_restart(job.owner);
      break;
    case Kind::Exchange:
      job.output.reset(new (std::nothrow) uint8_t[OA_MOBILE_MAX_REPLY]);
      if (job.output) {
        job.status = oa_mobile_v1_exchange(job.owner, job.input.get(), job.length,
                                            job.output.get(), OA_MOBILE_MAX_REPLY);
      }
      break;
  }
}

napi_value Result(napi_env env, const Job& job) {
  napi_value value = nullptr;
  if (job.kind == Kind::Exchange && job.status >= 0) {
    if (!job.status || job.status > OA_MOBILE_MAX_REPLY || !job.output) return nullptr;
    const auto length = static_cast<size_t>(job.status);
    napi_value buffer;
    void* destination = nullptr;
    if (napi_create_arraybuffer(env, length, &destination, &buffer) != napi_ok ||
        !destination) return nullptr;
    std::memcpy(destination, job.output.get(), length);
    if (napi_create_typedarray(env, napi_uint8_array, length, buffer, 0, &value) != napi_ok) {
      return nullptr;
    }
  } else if (job.status > kMaxOwner ||
             napi_create_int64(env, job.status, &value) != napi_ok) {
    return nullptr;
  }
  return value;
}

void Complete(napi_env env, napi_status status, void* opaque) {
  std::unique_ptr<Job> job(static_cast<Job*>(opaque));
  if (!env) return;
  napi_delete_async_work(env, job->work);
  napi_value value = status == napi_ok ? Result(env, *job) : nullptr;
  if (!value && napi_create_int32(env, OA_MOBILE_INTERNAL, &value) != napi_ok) return;
  napi_resolve_deferred(env, job->deferred, value);
}

template <Kind kind>
napi_value Schedule(napi_env env, napi_callback_info info) {
  napi_value args[3]{};
  size_t count = 3;
  if (pending.load() >= kJobLimit) {
    napi_throw_error(env, nullptr, "unavailable");
    return nullptr;
  }
  std::unique_ptr<Job> job(new (std::nothrow) Job(kind));
  if (!job || napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok ||
      count != (kind == Kind::Exchange ? 2U : 1U) || !ReadInput(env, *job, args)) {
    napi_throw_type_error(env, nullptr, "invalid");
    return nullptr;
  }
  napi_value promise = nullptr;
  napi_value label = nullptr;
  if (napi_create_string_utf8(env, "OnAgents.Harness", NAPI_AUTO_LENGTH, &label) != napi_ok ||
      napi_create_promise(env, &job->deferred, &promise) != napi_ok ||
      napi_create_async_work(env, nullptr, label, Execute, Complete, job.get(), &job->work) != napi_ok ||
      napi_queue_async_work(env, job->work) != napi_ok) {
    if (job->work) napi_delete_async_work(env, job->work);
    napi_throw_error(env, nullptr, "unavailable");
    return nullptr;
  }
  job.release();
  return promise;
}

napi_value Init(napi_env env, napi_value exports) {
  const napi_property_descriptor methods[] = {
      {"enter", nullptr, Schedule<Kind::Enter>, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"exchange", nullptr, Schedule<Kind::Exchange>, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"restart", nullptr, Schedule<Kind::Restart>, nullptr, nullptr, nullptr, napi_default, nullptr},
      {"leave", nullptr, Schedule<Kind::Leave>, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  if (napi_define_properties(env, exports, sizeof(methods) / sizeof(methods[0]), methods) != napi_ok) {
    return nullptr;
  }
  return exports;
}
}  // namespace

#ifdef ONAGENTS_NODE_TEST
NAPI_MODULE(onagents_harness, Init)
#else
static napi_module module = {1, 0, nullptr, Init, "onagents_harness", nullptr, {nullptr}};
__attribute__((constructor)) static void RegisterHarness() { napi_module_register(&module); }
#endif
