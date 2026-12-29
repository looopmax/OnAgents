#ifndef ONAGENTS_NATIVE_CHANNELS_H_
#define ONAGENTS_NATIVE_CHANNELS_H_

#include <windows.h>
#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <cstdint>
#include <map>
#include <memory>

namespace onagents {

// Only the window thread owns Flutter MethodResults. WM_APP carries no
// pointers or caller-controlled result data.
class NativeChannels {
 public:
  static constexpr UINT kResultsReady = WM_APP + 103;
  NativeChannels(HWND window, flutter::BinaryMessenger* messenger);
  ~NativeChannels();
  void Deliver();

 private:
  using Value = flutter::EncodableValue;
  using Channel = flutter::MethodChannel<Value>;
  using Result = std::unique_ptr<flutter::MethodResult<Value>>;
  struct Worker;
  Channel harness_;
  Channel github_;
  std::shared_ptr<Worker> worker_;
  std::map<uint64_t, Result> pending_;
  uint64_t next_ = 0;
  void Dispatch(bool auth, const flutter::MethodCall<Value>& call, Result result);
};

}  // namespace onagents
#endif  // ONAGENTS_NATIVE_CHANNELS_H_
