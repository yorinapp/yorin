cmake_minimum_required(VERSION 3.22)
project(yorin_discord LANGUAGES CXX)

# The Discord Social SDK's AAR (proprietary, never in this repo; docs/discord-presence.md). The build hands it over as
# DISCORD_SDK_AAR; its native library and C++ headers are read straight from it.
if(NOT DISCORD_SDK_AAR)
    message(FATAL_ERROR "DISCORD_SDK_AAR is not set")
endif()

set(SDK_DIR "${CMAKE_BINARY_DIR}/discord_sdk")
file(ARCHIVE_EXTRACT INPUT "${DISCORD_SDK_AAR}" DESTINATION "${SDK_DIR}"
     PATTERNS "jni/${ANDROID_ABI}/libdiscord_partner_sdk.so" "prefab/modules/discord_partner_sdk/include/*")

add_library(discord_partner_sdk SHARED IMPORTED)
set_target_properties(discord_partner_sdk PROPERTIES
    IMPORTED_LOCATION "${SDK_DIR}/jni/${ANDROID_ABI}/libdiscord_partner_sdk.so")

add_library(yorin_discord SHARED yorin_discord.cpp)
set_target_properties(yorin_discord PROPERTIES CXX_STANDARD 17 CXX_STANDARD_REQUIRED ON)
target_include_directories(yorin_discord PRIVATE "${SDK_DIR}/prefab/modules/discord_partner_sdk/include")
target_link_libraries(yorin_discord discord_partner_sdk log)
target_link_options(yorin_discord PRIVATE -Wl,-z,max-page-size=16384)
