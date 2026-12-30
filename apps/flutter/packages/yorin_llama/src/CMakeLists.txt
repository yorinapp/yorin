# libyorin_llama.so for Android: llama.cpp, built from the official ggml-org/llama.cpp source at one pinned release tag,
# linked statically into the small C API in yorin_llama.cpp. CPU only, no OpenMP.
#
# The source comes from GitHub's tarball for the tag, checked against its sha256 (tool/llama-version.env holds both;
# tool/build-ios.sh uses the same). YORIN_LLAMA_SRC (CMake variable or environment) points at an unpacked copy instead,
# for offline builds.
cmake_minimum_required(VERSION 3.18)
project(yorin_llama LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Pinned: ggml-org/llama.cpp release b13649 (2026-12-23). Change it here and in tool/llama-version.env together.
set(YORIN_LLAMA_TAG "b13649")
set(YORIN_LLAMA_SHA256 "f57ceea33ba0587eacf749fb525ddc46dc87bed6763ea2849e9d9c406bc3163c")

if(NOT YORIN_LLAMA_SRC AND DEFINED ENV{YORIN_LLAMA_SRC})
  set(YORIN_LLAMA_SRC "$ENV{YORIN_LLAMA_SRC}")
endif()

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_COMMON OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_APP OFF CACHE BOOL "" FORCE)
set(LLAMA_BUILD_MTMD OFF CACHE BOOL "" FORCE)
set(LLAMA_OPENSSL OFF CACHE BOOL "" FORCE)
set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_NATIVE OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE OFF CACHE BOOL "" FORCE)
set(GGML_CPU_KLEIDIAI OFF CACHE BOOL "" FORCE)
if(ANDROID_ABI STREQUAL "arm64-v8a")
  # Dot product instructions (every arm64 phone since 2018). The app checks /proc/cpuinfo for asimddp before it
  # offers the models, so an older CPU never runs this code.
  set(GGML_CPU_ARM_ARCH "armv8.2-a+dotprod" CACHE STRING "" FORCE)
endif()

if(YORIN_LLAMA_SRC)
  add_subdirectory("${YORIN_LLAMA_SRC}" llama-build EXCLUDE_FROM_ALL)
else()
  include(FetchContent)
  FetchContent_Declare(
    llama_cpp
    URL "https://github.com/ggml-org/llama.cpp/archive/refs/tags/${YORIN_LLAMA_TAG}.tar.gz"
    URL_HASH "SHA256=${YORIN_LLAMA_SHA256}"
  )
  FetchContent_GetProperties(llama_cpp)
  if(NOT llama_cpp_POPULATED)
    FetchContent_Populate(llama_cpp)
    add_subdirectory("${llama_cpp_SOURCE_DIR}" "${llama_cpp_BINARY_DIR}" EXCLUDE_FROM_ALL)
  endif()
endif()

add_library(yorin_llama SHARED yorin_llama.cpp)
target_compile_definitions(yorin_llama PRIVATE YORIN_LLAMA_TAG="${YORIN_LLAMA_TAG}")
target_link_libraries(yorin_llama PRIVATE llama)
if(ANDROID)
  target_link_libraries(yorin_llama PRIVATE log)
  # Android 15 devices with 16 KB pages need 16 KB-aligned segments; keep only the C API exported.
  target_link_options(yorin_llama PRIVATE "-Wl,-z,max-page-size=16384" "-Wl,--gc-sections" "-Wl,--exclude-libs,ALL")
  target_compile_options(yorin_llama PRIVATE -ffunction-sections -fdata-sections)
endif()
