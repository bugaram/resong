# Optional Discord Rich Presence on iOS

The standard Runner target reports Discord as unavailable and does not reference an SDK artifact. Enabling Rich Presence is a local Xcode setup; it needs no Pod or client secret.

## Opt in on a Mac

1. A team member with access to the Discord application `1578747038160519200` must enable the **Discord Social SDK** and **Public Client** in the Developer Portal and register the exact OAuth2 redirect URI `discord-1578747038160519200:/authorize/callback`. Obtain the official standalone C++ `discord_partner_sdk.xcframework` through the application's Social SDK downloads. Use a current release with the architecture slice you intend to build. A device build needs an iOS device slice; simulator support depends on the distribution.
2. From `app/ios`, create `DiscordSocialSDK/` and put the authorized XCFramework there. Generate the opt-in app plist from the normal Runner plist:

   ```sh
   mkdir -p DiscordSocialSDK
   cp Runner/Info.plist DiscordSocialSDK/Info.plist
   /usr/libexec/PlistBuddy -c 'Add :CFBundleURLTypes array' \
     -c 'Add :CFBundleURLTypes:0 dict' \
     -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes array' \
     -c 'Add :CFBundleURLTypes:0:CFBundleURLSchemes:0 string discord-1578747038160519200' \
     -c 'Add :LSApplicationQueriesSchemes array' \
     -c 'Add :LSApplicationQueriesSchemes:0 string discord' \
     -c 'Add :FlutterDeepLinkingEnabled bool false' DiscordSocialSDK/Info.plist
   ```

   The SDK handles the OAuth callback. This opt-in plist disables Flutter's automatic deep-link routing so callback URLs cannot become Dart route data. Regenerate the local plist when `Runner/Info.plist` changes.
3. Open `Runner.xcworkspace`. In the **Runner** target, add `DiscordSocialSDK/discord_partner_sdk.xcframework` to **General → Frameworks, Libraries, and Embedded Content** and select **Embed & Sign**. Xcode must link the framework in **Link Binary With Libraries** and embed it in the app. Keep the resulting `project.pbxproj` framework reference local. The bridge does not use voice or Krisp.
4. Create `DiscordSocialSDK/Local.xcconfig`:

   ```xcconfig
   RESONG_IOS_INFO_PLIST = DiscordSocialSDK/Info.plist
   GCC_PREPROCESSOR_DEFINITIONS = $(inherited) RESONG_DISCORD_SOCIAL_SDK=1
   CLANG_CXX_LANGUAGE_STANDARD = c++20
   IPHONEOS_DEPLOYMENT_TARGET = 15.1
   ```

   Debug, Profile, and Release pick up the ignored local configuration. To disable this integration, remove `Local.xcconfig` and the local Xcode framework reference.

## Device verification

Test authorization on a signed device with and without the Discord app installed, including the return to the Flutter scene and cancellation. Confirm that authorization completes only when the client is ready, playing a track publishes a Listening activity with title and artist, and pausing or disconnecting clears it. Explicit disconnect attempts to revoke the Discord application's tokens if the bridge has one in memory; Discord revocation affects all tokens for that user and application. Credentials stay in native memory and the bridge does not refresh or persist them. After relaunch the user must authorize again.

References: [Discord mobile account linking](https://docs.discord.com/developers/discord-social-sdk/development-guides/account-linking-on-mobile), [standalone C++ setup](https://docs.discord.com/developers/discord-social-sdk/getting-started/using-c++), and [Rich Presence](https://docs.discord.com/developers/discord-social-sdk/development-guides/setting-rich-presence).
