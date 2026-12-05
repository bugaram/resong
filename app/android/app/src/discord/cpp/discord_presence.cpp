#include <jni.h>

#include <algorithm>
#include <chrono>
#include <cstdint>
#include <memory>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#define DISCORDPP_IMPLEMENTATION
#include "discordpp.h"

namespace {

using Clock = std::chrono::steady_clock;
constexpr uint64_t kAppId = 1578747038160519200ULL;
constexpr auto kBrowserTimeout = std::chrono::minutes(2);
constexpr auto kRequestTimeout = std::chrono::seconds(30);
constexpr size_t kTextLimit = 128;

std::string ReadUtf8(JNIEnv* env, jbyteArray bytes) {
  // GetStringUTFChars returns JNI modified UTF-8, so pass real UTF-8 as bytes.
  const auto size = env->GetArrayLength(bytes);
  std::string text(size, '\0');
  env->GetByteArrayRegion(bytes, 0, size,
                          reinterpret_cast<jbyte*>(text.data()));
  return text;
}

std::string ActivityText(std::string text) {
  for (char& value : text) {
    const auto byte = static_cast<unsigned char>(value);
    if (byte < 0x20 || byte == 0x7f) {
      value = ' ';
    }
  }
  const auto first = text.find_first_not_of(' ');
  if (first == std::string::npos) {
    return {};
  }
  text = text.substr(first, text.find_last_not_of(' ') - first + 1);
  const auto is_continuation = [](unsigned char byte) {
    return (byte & 0xc0) == 0x80;
  };
  if (text.size() > kTextLimit) {
    size_t end = kTextLimit;
    while (is_continuation(text[end])) {
      --end;
    }
    text.resize(end);
  }
  if (std::count_if(text.begin(), text.end(), [is_continuation](char byte) {
        return !is_continuation(byte);
      }) == 1) {
    text = '"' + text + '"';
  }
  return text;
}

struct Completion {
  jlong request;
  const char* error;
};

// Every SDK method and callback runs on the Android main looper. SDK callbacks
// hold weak references so a timed-out or detached client cannot reply later.
class Session : public std::enable_shared_from_this<Session> {
 public:
  explicit Session(std::vector<Completion>& completions)
      : completions_(completions) {}

  ~Session() { StopClient(); }

  bool Linked() const {
    return phase_ == Phase::kLinked &&
           client_.GetStatus() == discordpp::Client::Status::Ready;
  }

  bool Busy() const { return request_ != 0; }
  bool Revoking() const { return phase_ == Phase::kRevoking; }
  bool Finished() const { return phase_ == Phase::kFinished; }

  void Authorize(jlong request) {
    request_ = request;
    deadline_ = Clock::now() + kBrowserTimeout;
    const auto verifier = client_.CreateAuthorizationCodeVerifier();
    discordpp::AuthorizationArgs args;
    args.SetClientId(kAppId);
    args.SetScopes(discordpp::Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(verifier.Challenge());
    client_.Authorize(args, [weak = weak_from_this(), verifier](
                                auto response, auto code, auto redirect) {
      auto session = weak.lock();
      if (!session || session->phase_ != Phase::kAuthorizing) {
        return;
      }
      if (!response.Successful()) {
        session->Finish(response.Type() == discordpp::ErrorType::Aborted
                            ? "authorization_cancelled"
                            : "authorization_failed");
        return;
      }
      session->phase_ = Phase::kExchanging;
      session->deadline_ = Clock::now() + kRequestTimeout;
      session->client_.GetToken(
          kAppId, code, verifier.Verifier(), redirect,
          [weak](auto response, std::string access_token,
                 std::string refresh_token, auto token_type, int32_t, auto) {
            auto session = weak.lock();
            if (!session || session->phase_ != Phase::kExchanging) {
              return;
            }
            if (!response.Successful() || access_token.empty()) {
              session->Finish("token_exchange_failed");
              return;
            }
            session->revocation_token_ =
                refresh_token.empty() ? access_token : std::move(refresh_token);
            session->Connect(token_type, access_token);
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
      Finish(Revoking() ? "revocation_timeout" : "authorization_timeout");
    }
    if (activity_request_ && now >= activity_deadline_) {
      client_.ClearRichPresence();
      has_activity_ = false;
      Complete(activity_request_, "activity_timeout");
    }
  }

  void SetActivity(jlong request, std::string_view title, std::string_view artist) {
    if (activity_request_) {
      completions_.push_back({request, "activity_pending"});
      return;
    }
    discordpp::Activity activity;
    activity.SetType(discordpp::ActivityTypes::Listening);
    activity.SetDetails(title);
    if (!artist.empty()) {
      activity.SetState(artist);
    }
    has_activity_ = true;
    activity_request_ = request;
    activity_deadline_ = Clock::now() + kRequestTimeout;
    client_.UpdateRichPresence(activity, [weak = weak_from_this(), request](auto response) {
      if (auto session = weak.lock(); session && session->activity_request_ == request) {
        session->Complete(session->activity_request_,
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

  void Disconnect(jlong request) {
    StopClient();
    Complete(request_, "authorization_cancelled");
    request_ = request;
    phase_ = Phase::kRevoking;
    if (revocation_token_.empty()) {
      Finish();
      return;
    }
    deadline_ = Clock::now() + kRequestTimeout;
    client_.RevokeToken(kAppId, std::exchange(revocation_token_, {}),
                        [weak = weak_from_this()](auto response) {
      if (auto session = weak.lock(); session && session->Revoking()) {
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

  void Connect(discordpp::AuthorizationTokenType token_type, std::string_view token) {
    client_.UpdateToken(token_type, token, [weak = weak_from_this()](auto response) {
      auto session = weak.lock();
      if (!session || session->phase_ != Phase::kExchanging) {
        return;
      }
      if (!response.Successful()) {
        session->Finish("token_update_failed");
        return;
      }
      session->phase_ = Phase::kConnecting;
      session->deadline_ = Clock::now() + kRequestTimeout;
      session->client_.Connect();
    });
  }

  void StopClient() {
    if (std::exchange(phase_, Phase::kFinished) == Phase::kAuthorizing) {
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
    revocation_token_.clear();
    Complete(request_, error);
  }

  void Complete(jlong& request, const char* error = nullptr) {
    if (request != 0) {
      completions_.push_back({std::exchange(request, 0), error});
    }
  }

  std::vector<Completion>& completions_;
  discordpp::Client client_;
  Phase phase_ = Phase::kAuthorizing;
  std::string revocation_token_;
  jlong request_ = 0;
  Clock::time_point deadline_{};
  jlong activity_request_ = 0;
  Clock::time_point activity_deadline_{};
  bool has_activity_ = false;
};

struct Bridge {
  std::vector<Completion> completions;
  std::shared_ptr<Session> session;
};

Bridge* FromHandle(jlong handle) {
  return reinterpret_cast<Bridge*>(static_cast<intptr_t>(handle));
}

}  // namespace

extern "C" JNIEXPORT jlong JNICALL
Java_dev_resong_resong_DiscordPresence_nativeCreate(JNIEnv*, jobject) {
  return reinterpret_cast<intptr_t>(new Bridge);
}

extern "C" JNIEXPORT void JNICALL
Java_dev_resong_resong_DiscordPresence_nativeDestroy(JNIEnv*, jobject, jlong handle) {
  delete FromHandle(handle);
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_resong_resong_DiscordPresence_nativePump(JNIEnv* env, jobject owner, jlong handle) {
  auto& bridge = *FromHandle(handle);
  if (bridge.session) {
    discordpp::RunCallbacks();
    bridge.session->Tick();
    if (bridge.session->Finished()) {
      bridge.session.reset();
    }
  }

  // Deliver replies after RunCallbacks has unwound, with this call's JNIEnv.
  auto replies = std::exchange(bridge.completions, {});
  if (!replies.empty()) {
    const auto owner_class = env->GetObjectClass(owner);
    const auto complete = env->GetMethodID(owner_class, "complete", "(JLjava/lang/String;)V");
    if (complete != nullptr) {
      for (const auto& reply : replies) {
        const auto error = reply.error ? env->NewStringUTF(reply.error) : nullptr;
        env->CallVoidMethod(owner, complete, reply.request, error);
        env->DeleteLocalRef(error);
        if (env->ExceptionCheck()) {
          break;
        }
      }
    }
  }
  return bridge.session != nullptr;
}

extern "C" JNIEXPORT jboolean JNICALL
Java_dev_resong_resong_DiscordPresence_nativeIsLinked(JNIEnv*, jobject, jlong handle) {
  const auto& session = FromHandle(handle)->session;
  return session && session->Linked();
}

extern "C" JNIEXPORT void JNICALL
Java_dev_resong_resong_DiscordPresence_nativeAuthorize(JNIEnv*, jobject, jlong handle,
                                                     jlong request) {
  auto& bridge = *FromHandle(handle);
  if (bridge.session && bridge.session->Linked()) {
    bridge.completions.push_back({request, nullptr});
  } else if (bridge.session && bridge.session->Busy()) {
    bridge.completions.push_back({request, "discord_request_pending"});
  } else {
    bridge.session.reset();
    bridge.session = std::make_shared<Session>(bridge.completions);
    bridge.session->Authorize(request);
  }
}

extern "C" JNIEXPORT void JNICALL
Java_dev_resong_resong_DiscordPresence_nativeDisconnect(JNIEnv*, jobject, jlong handle,
                                                      jlong request) {
  auto& bridge = *FromHandle(handle);
  if (!bridge.session || bridge.session->Finished()) {
    bridge.completions.push_back({request, nullptr});
  } else if (bridge.session->Revoking()) {
    bridge.completions.push_back({request, "discord_request_pending"});
  } else {
    bridge.session->Disconnect(request);
  }
}

extern "C" JNIEXPORT void JNICALL
Java_dev_resong_resong_DiscordPresence_nativeClearActivity(JNIEnv*, jobject, jlong handle,
                                                         jlong request) {
  auto& bridge = *FromHandle(handle);
  if (bridge.session) {
    bridge.session->ClearActivity();
  }
  bridge.completions.push_back({request, nullptr});
}

extern "C" JNIEXPORT void JNICALL
Java_dev_resong_resong_DiscordPresence_nativeSetActivity(JNIEnv* env, jobject, jlong handle,
                                                       jlong request, jbyteArray title,
                                                       jbyteArray artist) {
  auto& bridge = *FromHandle(handle);
  if (!bridge.session || !bridge.session->Linked()) {
    bridge.completions.push_back({request, "discord_not_linked"});
    return;
  }
  const auto details = ActivityText(ReadUtf8(env, title));
  if (details.empty()) {
    bridge.completions.push_back({request, "invalid_activity"});
    return;
  }
  bridge.session->SetActivity(request, details, ActivityText(ReadUtf8(env, artist)));
}
