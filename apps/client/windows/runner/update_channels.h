#ifndef ONAGENTS_UPDATE_CHANNELS_H_
#define ONAGENTS_UPDATE_CHANNELS_H_

#include <windows.h>
#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>
#include <string>

namespace onagents {

class UpdateChannels {
 public:
  UpdateChannels(HWND window, flutter::BinaryMessenger* messenger);
  ~UpdateChannels();

  bool suppressAutoExitInstall() const { return suppress_auto_exit_install_; }
  void TryLaunchReadyInstall();

 private:
  using Value = flutter::EncodableValue;
  using Channel = flutter::MethodChannel<Value>;
  using Result = std::unique_ptr<flutter::MethodResult<Value>>;

  HWND window_;
  Channel channel_;
  bool suppress_auto_exit_install_ = false;
  bool ready_install_attempted_ = false;

  void Handle(const flutter::MethodCall<Value>& call, Result result);
  std::wstring ExpectedHelperPath() const;
  bool ValidateJobPath(const std::wstring& path, std::wstring* canonical_out) const;
  bool SpawnHelper(const std::wstring& helper_path,
                   const std::wstring& job_path) const;
};

}  // namespace onagents
#endif  // ONAGENTS_UPDATE_CHANNELS_H_
