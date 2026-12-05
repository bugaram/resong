cmake_minimum_required(VERSION 3.18)
project(resong_discord_presence LANGUAGES CXX)

find_package(discord_partner_sdk REQUIRED CONFIG)

add_library(resong_discord_presence SHARED discord_presence.cpp)
target_compile_features(resong_discord_presence PRIVATE cxx_std_20)
if(RESONG_DISCORD_ANDROID_INCLUDE_DIR)
    target_include_directories(resong_discord_presence PRIVATE "${RESONG_DISCORD_ANDROID_INCLUDE_DIR}")
endif()
target_link_libraries(resong_discord_presence PRIVATE discord_partner_sdk::discord_partner_sdk)
