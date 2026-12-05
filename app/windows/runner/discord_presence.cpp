#include "discord_presence.h"

#include <flutter/standard_method_codec.h>

#include <utility>

#ifdef RESONG_DISCORD_SOCIAL_SDK
#include <algorithm>
#include <chrono>
#include <cstdint>
#include <string>
#include <string_view>
#include <variant>

#define DISCORDPP_IMPLEMENTATION
#include "discordpp.h"
#endif

namespace {

using Value = flutter::EncodableValue;
using Result = std::unique_ptr<flutter::MethodResult<Value>>;

#ifdef RESONG_DISCORD_SOCIAL_SDK
constexpr uint64_t kApplicationId = 1578747038160519200ULL;
constexpr size_t kActivityTextLimit = 128;
using Clock = std::chrono::steady_clock;
constexpr auto kRequestTimeout = std::chrono::seconds(30);
constexpr auto kBrowserTimeout = std::chrono::minutes(2);

const std::string* StringArgument(const flutter::EncodableMap& arguments,
                                  const char* name) {
  const auto entry = arguments.find(Value(name));
  return entry == arguments.end() ? nullptr
                                  : std::get_if<std::string>(&entry->second);
}

std::string ActivityText(std::string value) {
  for (char& byte : value) {
    const auto ascii = static_cast<unsigned char>(byte);
    if (ascii < 0x20 || ascii == 0x7f) {
      byte = ' ';
    }
  }
  const auto start = value.find_first_not_of(' ');
  if (start == std::string::npos) {
    return {};
  }
  value = value.substr(start, value.find_last_not_of(' ') - start + 1);
  if (value.size() > kActivityTextLimit) {
    size_t end = kActivityTextLimit;
    // Do not cut into a multi-byte UTF-8 character.
    while ((static_cast<unsigned char>(value[end]) & 0xc0) == 0x80) {
      --end;
    }
    value.resize(end);
  }
  // The SDK requires two characters even for a real one-character title.
  const auto characters = std::count_if(value.begin(), value.end(),
      [](unsigned char byte) { return (byte & 0xc0) != 0x80; });
  if (characters == 1) {
    return '"' + value + '"';
  }
  return value;
}

void Complete(Result& pending, const char* error = nullptr) {
  auto result = std::move(pending);
  if (result) {
    if (error) {
      result->Error(error);
    } else {
      result->Success();
    }
  }
}
#endif

}  // namespace

#ifdef RESONG_DISCORD_SOCIAL_SDK
// One SDK client per authorization attempt. The window's timer is the only
// callback pump, and callbacks hold weak references to the current session.
class DiscordPresence::Session
    : public std::enable_shared_from_this<DiscordPresence::Session> {
 public:
  ~Session() { StopClient(); }

  bool linked() const {
    return phase_ == Phase::kLinked &&
           client_.GetStatus() == discordpp::Client::Status::Ready;
  }

  bool busy() const { return static_cast<bool>(request_); }
  bool revoking() const { return phase_ == Phase::kRevoking; }
  bool finished() const { return phase_ == Phase::kFinished; }

  void Authorize(Result result) {
    request_ = std::move(result);
    deadline_ = Clock::now() + kBrowserTimeout;
    const auto verifier = client_.CreateAuthorizationCodeVerifier();
    discordpp::AuthorizationArgs args{};
    args.SetClientId(kApplicationId);
    args.SetScopes(discordpp::Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(verifier.Challenge());

    client_.Authorize(args, [weak = weak_from_this(), verifier](
                                auto response, auto code, auto redirect) {
      auto session = weak.lock();
      if (!session || session->phase_ != Phase::kAuthorizing) {
        return;
      }
      session->phase_ = Phase::kExchanging;
      if (!response.Successful()) {
        session->Finish(response.Type() == discordpp::ErrorType::Aborted
                            ? "authorization_cancelled"
                            : "authorization_failed");
        return;
      }
      session->deadline_ = Clock::now() + kRequestTimeout;
      session->client_.GetToken(
          kApplicationId, code, verifier.Verifier(), redirect,
          [weak](auto response, std::string access_token,
                 std::string refresh_token, auto token_type, int32_t, auto) {
            if (auto session = weak.lock();
                session && session->phase_ == Phase::kExchanging) {
              if (!response.Successful() || access_token.empty()) {
                session->Finish("token_exchange_failed");
                return;
              }
              session->revocation_token_ = refresh_token.empty()
                                               ? access_token
                                               : std::move(refresh_token);
              session->UseToken(token_type, access_token);
            }
          });
    });
  }

  void Tick() {
    const auto now = Clock::now();
    if (phase_ == Phase::kConnecting &&
        client_.GetStatus() == discordpp::Client::Status::Ready) {
      phase_ = Phase::kLinked;
      Complete(request_);
    }
    if (request_ && now >= deadline_) {
      Finish(phase_ == Phase::kRevoking ? "revocation_timeout"
                                        : "authorization_timeout");
    }
    if (activity_request_ && now >= activity_deadline_) {
      Complete(activity_request_, "activity_timeout");
    }
  }

  void SetActivity(const flutter::EncodableMap& arguments, Result result) {
    const auto* type = StringArgument(arguments, "type");
    const auto* title = StringArgument(arguments, "title");
    const auto* artist = StringArgument(arguments, "artist");
    if (!type || *type != "listening" || !title || !artist) {
      result->Error("invalid_activity");
      return;
    }
    const auto details = ActivityText(*title);
    const auto state = ActivityText(*artist);
    if (details.empty()) {
      result->Error("invalid_activity");
      return;
    }
    if (activity_request_) {
      result->Error("activity_pending");
      return;
    }

    discordpp::Activity activity;
    activity.SetType(discordpp::ActivityTypes::Listening);
    activity.SetDetails(std::string_view(details));
    if (!state.empty()) {
      activity.SetState(std::string_view(state));
    }

    has_activity_ = true;
    activity_request_ = std::move(result);
    activity_deadline_ = Clock::now() + kRequestTimeout;
    client_.UpdateRichPresence(
        activity, [weak = weak_from_this(), request = ++activity_sequence_](
                      auto response) {
          if (auto session = weak.lock();
              session && request == session->activity_sequence_) {
            Complete(session->activity_request_,
                     response.Successful() ? nullptr : "activity_failed");
          }
        });
  }

  void ClearActivity() {
    if (std::exchange(has_activity_, false)) {
      client_.ClearRichPresence();
    }
    Complete(activity_request_);
  }

  void Disconnect(Result result) {
    StopClient();
    Complete(request_, "authorization_cancelled");
    request_ = std::move(result);
    phase_ = Phase::kRevoking;
    if (revocation_token_.empty()) {
      Finish();
      return;
    }
    deadline_ = Clock::now() + kRequestTimeout;
    client_.RevokeToken(kApplicationId, std::exchange(revocation_token_, {}),
                        [weak = weak_from_this()](auto response) {
      if (auto session = weak.lock(); session &&
          session->phase_ == Phase::kRevoking) {
        session->Finish(response.Successful() ? nullptr : "revocation_failed");
      }
    });
  }

 private:
  enum class Phase {
    kAuthorizing,
    kExchanging,
    kConnecting,
    kLinked,
    kRevoking,
    kFinished,
  };

  void UseToken(discordpp::AuthorizationTokenType type, std::string_view token) {
    client_.UpdateToken(type, token, [weak = weak_from_this()](auto response) {
      if (auto session = weak.lock();
          session && session->phase_ == Phase::kExchanging) {
        if (!response.Successful()) {
          session->Finish("token_update_failed");
          return;
        }
        session->phase_ = Phase::kConnecting;
        session->deadline_ = Clock::now() + kRequestTimeout;
        session->client_.Connect();
      }
    });
  }

  void StopClient() {
    if (phase_ == Phase::kAuthorizing) {
      client_.AbortAuthorize();
    }
    ClearActivity();
    const auto status = client_.GetStatus();
    if (status != discordpp::Client::Status::Disconnected &&
        status != discordpp::Client::Status::Disconnecting) {
      client_.Disconnect();
    }
  }

  void Finish(const char* error = nullptr) {
    StopClient();
    phase_ = Phase::kFinished;
    revocation_token_.clear();
    Complete(request_, error);
  }

  discordpp::Client client_;
  Phase phase_ = Phase::kAuthorizing;
  std::string revocation_token_;
  Result request_;
  Clock::time_point deadline_;
  Result activity_request_;
  Clock::time_point activity_deadline_;
  uint64_t activity_sequence_ = 0;
  bool has_activity_ = false;
};
#endif

DiscordPresence::DiscordPresence(HWND window, flutter::BinaryMessenger* messenger)
    : channel_(messenger, "resong/discord_presence",
               &flutter::StandardMethodCodec::GetInstance()) {
#ifdef RESONG_DISCORD_SOCIAL_SDK
  window_ = window;
  timer_ = SetTimer(window_, reinterpret_cast<UINT_PTR>(this), 16, nullptr);
#endif
  channel_.SetMethodCallHandler(
      [this](const auto& call, auto result) {
        HandleMethod(call, std::move(result));
      });
}

DiscordPresence::~DiscordPresence() {
  channel_.SetMethodCallHandler(nullptr);
#ifdef RESONG_DISCORD_SOCIAL_SDK
  if (timer_) {
    KillTimer(window_, timer_);
  }
  session_.reset();
#endif
}

bool DiscordPresence::HandleTimer(WPARAM timer) {
#ifdef RESONG_DISCORD_SOCIAL_SDK
  if (timer_ && timer == timer_) {
    discordpp::RunCallbacks();
    if (session_) {
      session_->Tick();
      if (session_->finished()) {
        session_.reset();
      }
    }
    return true;
  }
#endif
  return false;
}

void DiscordPresence::HandleMethod(const flutter::MethodCall<Value>& call,
                                   Result result) {
  const auto& method = call.method_name();
#ifdef RESONG_DISCORD_SOCIAL_SDK
  if (timer_) {
    const bool linked = session_ && session_->linked();
    if (method == "getStatus") {
      result->Success(Value(linked ? "linked" : "disconnected"));
      return;
    }
    if (method == "authorize") {
      if (linked) {
        result->Success();
      } else if (session_ && session_->busy()) {
        result->Error("discord_request_pending");
      } else {
        session_ = std::make_shared<Session>();
        session_->Authorize(std::move(result));
      }
      return;
    }
    if (method == "disconnect") {
      if (!session_ || session_->finished()) {
        result->Success();
      } else if (session_->revoking()) {
        result->Error("discord_request_pending");
      } else {
        session_->Disconnect(std::move(result));
      }
      return;
    }
    if (method == "clearActivity") {
      if (session_) {
        session_->ClearActivity();
      }
      result->Success();
      return;
    }
    if (method == "setActivity") {
      const auto* arguments =
          std::get_if<flutter::EncodableMap>(call.arguments());
      if (!linked) {
        result->Error("discord_not_linked");
      } else if (!arguments) {
        result->Error("invalid_activity");
      } else {
        session_->SetActivity(*arguments, std::move(result));
      }
      return;
    }
  }
#endif
  if (method == "getStatus") {
    result->Success(Value("unavailable"));
  } else if (method == "authorize" || method == "disconnect" ||
             method == "setActivity" || method == "clearActivity") {
    result->Error("discord_unavailable");
  } else {
    result->NotImplemented();
  }
}
