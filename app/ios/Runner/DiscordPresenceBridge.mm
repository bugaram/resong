#import "DiscordPresenceBridge.h"

#if RESONG_DISCORD_SOCIAL_SDK
#include <chrono>
#include <memory>
#include <string>
#include <string_view>
#include <utility>

#define DISCORDPP_IMPLEMENTATION
#include <discord_partner_sdk/discordpp.h>

namespace {

constexpr uint64_t kApplicationId = 1578747038160519200ULL;
using Client = discordpp::Client;
using Clock = std::chrono::steady_clock;
constexpr auto kAuthorizationTimeout = std::chrono::minutes(2);
constexpr auto kRequestTimeout = std::chrono::seconds(30);

void Complete(DiscordPresenceCompletion &pending, NSString *error = nil) {
  auto completion = std::exchange(pending, nullptr);
  if (completion) {
    completion(error);
  }
}

class Session : public std::enable_shared_from_this<Session> {
 public:
  bool Linked() const {
    return phase_ == Phase::Linked && client_.GetStatus() == Client::Status::Ready;
  }

  bool Busy() const { return request_ != nil; }
  bool Finished() const { return phase_ == Phase::Finished; }

  void Authorize(DiscordPresenceCompletion completion) {
    request_ = [completion copy];
    deadline_ = Clock::now() + kAuthorizationTimeout;
    const auto verifier = client_.CreateAuthorizationCodeVerifier();
    discordpp::AuthorizationArgs args{};
    args.SetClientId(kApplicationId);
    args.SetScopes(Client::GetDefaultPresenceScopes());
    args.SetCodeChallenge(verifier.Challenge());

    client_.Authorize(args, [weak = weak_from_this(), verifier](auto result, auto code, auto redirect) {
      auto session = weak.lock();
      if (!session || session->phase_ != Phase::Authorizing) {
        return;
      }
      if (!result.Successful()) {
        session->Finish(result.Type() == discordpp::ErrorType::Aborted
                            ? @"authorization_cancelled" : @"authorization_failed");
        return;
      }
      session->phase_ = Phase::Exchanging;
      session->deadline_ = Clock::now() + kRequestTimeout;
      session->client_.GetToken(kApplicationId, code, verifier.Verifier(), redirect,
          [weak](auto response, std::string accessToken, std::string refreshToken,
                 auto tokenType, int32_t, auto) {
        auto session = weak.lock();
        if (!session || session->phase_ != Phase::Exchanging) {
          return;
        }
        if (!response.Successful() || accessToken.empty()) {
          session->Finish(@"token_exchange_failed");
          return;
        }
        session->revocationToken_ = refreshToken.empty() ? accessToken : std::move(refreshToken);
        session->Connect(tokenType, accessToken);
      });
    });
  }

  void Tick() {
    const auto now = Clock::now();
    const auto status = client_.GetStatus();
    if (phase_ == Phase::Connecting && status == Client::Status::Ready) {
      phase_ = Phase::Linked;
      Complete(request_);
    }
    if (phase_ == Phase::Disconnecting && revocationDone_ &&
        status == Client::Status::Disconnected) {
      Finish(revocationFailed_ ? @"revocation_failed" : nil);
    }
    if (request_ && now >= deadline_) {
      Finish(phase_ == Phase::Disconnecting ? @"disconnect_timeout" : @"authorization_timeout");
    }
    if (activityRequest_ && now >= activityDeadline_) {
      Complete(activityRequest_, @"activity_timeout");
    }
  }

  void SetActivity(NSString *title, NSString *artist, DiscordPresenceCompletion completion) {
    if (activityRequest_) {
      completion(@"activity_pending");
      return;
    }
    discordpp::Activity activity;
    activity.SetType(discordpp::ActivityTypes::Listening);
    activity.SetDetails(std::string_view(title.UTF8String));
    if (artist.length > 0) {
      activity.SetState(std::string_view(artist.UTF8String));
    }
    hasActivity_ = true;
    activityRequest_ = [completion copy];
    activityDeadline_ = Clock::now() + kRequestTimeout;
    client_.UpdateRichPresence(activity, [weak = weak_from_this(), sequence = ++activitySequence_](
                                            auto result) {
      if (auto session = weak.lock(); session && sequence == session->activitySequence_) {
        Complete(session->activityRequest_, result.Successful() ? nil : @"activity_failed");
      }
    });
  }

  void ClearActivity() {
    if (std::exchange(hasActivity_, false)) {
      client_.ClearRichPresence();
    }
    Complete(activityRequest_);
  }

  bool Disconnecting() const { return phase_ == Phase::Disconnecting; }

  void Disconnect(DiscordPresenceCompletion completion) {
    const bool abortAuthorization = phase_ == Phase::Authorizing;
    phase_ = Phase::Disconnecting;
    StopClient(abortAuthorization);
    Complete(request_, @"authorization_cancelled");
    request_ = [completion copy];
    deadline_ = Clock::now() + kRequestTimeout;
    if (revocationToken_.empty()) {
      revocationDone_ = true;
      return;
    }
    client_.RevokeToken(kApplicationId, std::exchange(revocationToken_, {}),
                        [weak = weak_from_this()](auto result) {
      if (auto session = weak.lock(); session && session->Disconnecting()) {
        session->revocationDone_ = true;
        session->revocationFailed_ = !result.Successful();
      }
    });
  }

 private:
  enum class Phase { Authorizing, Exchanging, Connecting, Linked, Disconnecting, Finished };

  void Connect(discordpp::AuthorizationTokenType type, const std::string &token) {
    client_.UpdateToken(type, token, [weak = weak_from_this()](auto result) {
      auto session = weak.lock();
      if (!session || session->phase_ != Phase::Exchanging) {
        return;
      }
      if (!result.Successful()) {
        session->Finish(@"token_update_failed");
        return;
      }
      session->phase_ = Phase::Connecting;
      session->deadline_ = Clock::now() + kRequestTimeout;
      session->client_.Connect();
    });
  }

  void StopClient(bool abortAuthorization) {
    if (abortAuthorization) {
      client_.AbortAuthorize();
    }
    ClearActivity();
    const auto status = client_.GetStatus();
    if (status != Client::Status::Disconnected && status != Client::Status::Disconnecting) {
      client_.Disconnect();
    }
  }

  void Finish(NSString *error) {
    const bool abortAuthorization = phase_ == Phase::Authorizing;
    phase_ = Phase::Finished;
    StopClient(abortAuthorization);
    revocationToken_.clear();
    Complete(request_, error);
  }

  Client client_;
  Phase phase_ = Phase::Authorizing;
  std::string revocationToken_;
  DiscordPresenceCompletion request_ = nil;
  DiscordPresenceCompletion activityRequest_ = nil;
  Clock::time_point deadline_;
  Clock::time_point activityDeadline_;
  uint64_t activitySequence_ = 0;
  bool hasActivity_ = false;
  bool revocationDone_ = false;
  bool revocationFailed_ = false;
};

}  // namespace
#endif

@implementation DiscordPresenceBridge {
#if RESONG_DISCORD_SOCIAL_SDK
  std::shared_ptr<Session> _session;
  NSTimer *_callbackTimer;
#endif
}

- (NSString *)status {
#if RESONG_DISCORD_SOCIAL_SDK
  return _session && _session->Linked() ? @"linked" : @"disconnected";
#else
  return @"unavailable";
#endif
}

- (void)authorize:(DiscordPresenceCompletion)completion {
#if RESONG_DISCORD_SOCIAL_SDK
  if (_session && _session->Linked()) {
    completion(nil);
    return;
  }
  if (_session && _session->Busy()) {
    completion(@"discord_request_pending");
    return;
  }
  _session = std::make_shared<Session>();
  _session->Authorize(completion);
  if (!_callbackTimer) {
    __weak DiscordPresenceBridge *weakSelf = self;
    _callbackTimer = [NSTimer timerWithTimeInterval:1.0 / 30.0 repeats:YES block:^(NSTimer *timer) {
      DiscordPresenceBridge *bridge = weakSelf;
      if (bridge) {
        [bridge runCallbacks];
      } else {
        [timer invalidate];
      }
    }];
    [NSRunLoop.mainRunLoop addTimer:_callbackTimer forMode:NSRunLoopCommonModes];
  }
#else
  completion(@"discord_unavailable");
#endif
}

- (void)setActivityWithTitle:(NSString *)title
                      artist:(NSString *)artist
                  completion:(DiscordPresenceCompletion)completion {
#if RESONG_DISCORD_SOCIAL_SDK
  if (!_session || !_session->Linked()) {
    completion(@"discord_not_linked");
    return;
  }
  _session->SetActivity(title, artist, completion);
#else
  completion(@"discord_unavailable");
#endif
}

- (NSString *)clearActivity {
#if RESONG_DISCORD_SOCIAL_SDK
  if (_session) {
    _session->ClearActivity();
  }
  return nil;
#else
  return @"discord_unavailable";
#endif
}

- (void)disconnect:(DiscordPresenceCompletion)completion {
#if RESONG_DISCORD_SOCIAL_SDK
  if (!_session || _session->Finished()) {
    completion(nil);
  } else if (_session->Disconnecting()) {
    completion(@"discord_request_pending");
  } else {
    _session->Disconnect(completion);
  }
#else
  completion(@"discord_unavailable");
#endif
}

#if RESONG_DISCORD_SOCIAL_SDK
- (void)runCallbacks {
  discordpp::RunCallbacks();
  const auto session = _session;
  session->Tick();
  if (session == _session && session->Finished()) {
    _session.reset();
    [_callbackTimer invalidate];
    _callbackTimer = nil;
  }
}

- (void)dealloc {
  [_callbackTimer invalidate];
}
#endif

@end
