cmake_minimum_required(VERSION 3.22.1)
project(yorin_llama LANGUAGES C CXX)

set(CMAKE_C_STANDARD 11)
set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# The pinned official llama.cpp source (fetched by Gradle, see build.gradle.kts): static, CPU only, no network code.
set(BUILD_SHARED_LIBS OFF)
set(LLAMA_BUILD_COMMON ON)
set(LLAMA_BUILD_TESTS OFF)
set(LLAMA_BUILD_TOOLS OFF)
set(LLAMA_BUILD_EXAMPLES OFF)
set(LLAMA_BUILD_SERVER OFF)
set(LLAMA_BUILD_APP OFF)
set(LLAMA_BUILD_UI OFF)
set(LLAMA_OPENSSL OFF)
set(LLAMA_CURL OFF)
set(GGML_NATIVE OFF)
set(GGML_OPENMP OFF)
set(GGML_LLAMAFILE OFF)
set(GGML_CPU_KLEIDIAI OFF)
# Every 64-bit phone with 6 GB of RAM has the dot-product instructions.
set(GGML_CPU_ARM_ARCH "armv8.2-a+dotprod")

add_subdirectory(${LLAMA_SRC} build-llama)

add_library(yorin_llama SHARED yorin_llama.cpp)
target_include_directories(yorin_llama PRIVATE
        ${LLAMA_SRC}/common ${LLAMA_SRC}/include ${LLAMA_SRC}/ggml/include)
target_link_libraries(yorin_llama PRIVATE llama llama-common android log)
target_link_options(yorin_llama PRIVATE -Wl,--gc-sections -Wl,--exclude-libs,ALL -Wl,-z,max-page-size=16384)
