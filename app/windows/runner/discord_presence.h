#ifndef RUNNER_DISCORD_PRESENCE_H_
#define RUNNER_DISCORD_PRESENCE_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>

class DiscordPresence {
 public:
  DiscordPresence(HWND window, flutter::BinaryMessenger* messenger);
  ~DiscordPresence();

  bool HandleTimer(WPARAM timer);

 private:
  void HandleMethod(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  flutter::MethodChannel<flutter::EncodableValue> channel_;
#ifdef RESONG_DISCORD_SOCIAL_SDK
  class Session;
  std::shared_ptr<Session> session_;
  HWND window_ = nullptr;
  UINT_PTR timer_ = 0;
#endif
};

#endif  // RUNNER_DISCORD_PRESENCE_H_
