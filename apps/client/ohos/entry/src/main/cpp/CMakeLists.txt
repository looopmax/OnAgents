cmake_minimum_required(VERSION 3.16)
project(onagents_harness LANGUAGES C CXX)
if(NOT OHOS_ARCH STREQUAL "arm64-v8a")
  message(FATAL_ERROR "OnAgents requires the arm64-v8a OHOS SDK")
endif()
find_program(CARGO_BIN cargo NO_CMAKE_FIND_ROOT_PATH)
if(NOT CARGO_BIN)
  message(FATAL_ERROR "Install Rust and the aarch64-unknown-linux-ohos target first")
endif()

get_filename_component(ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../.." ABSOLUTE)
set(TRIPLE aarch64-unknown-linux-ohos)
set(OUT "${CMAKE_BINARY_DIR}/rust")
set(ARCHIVE "${OUT}/${TRIPLE}/release/libonagents_mobile.a")
# Cargo performs incremental dependency checks. Compile SQLite with the
# SDK's musl headers instead of resolving the build machine's libsqlite.
add_custom_target(onagents_rust
  COMMAND "${CMAKE_COMMAND}" -E env
    "CC_aarch64_unknown_linux_ohos=${CMAKE_C_COMPILER}"
    "CFLAGS_aarch64_unknown_linux_ohos=--target=aarch64-linux-ohos --sysroot=\"${CMAKE_SYSROOT}\" -fPIC"
    "AR_aarch64_unknown_linux_ohos=${CMAKE_AR}"
    "CC_SHELL_ESCAPED_FLAGS=1"
    "LIBSQLITE3_SYS_USE_PKG_CONFIG=0"
    "CARGO_TARGET_DIR=${OUT}"
    "${CARGO_BIN}" build --locked --release --target "${TRIPLE}" -p onagents-mobile
  WORKING_DIRECTORY "${ROOT}"
  BYPRODUCTS "${ARCHIVE}"
  VERBATIM
)
add_library(onagents_harness SHARED harness_napi.cpp)
add_dependencies(onagents_harness onagents_rust)
target_compile_features(onagents_harness PRIVATE cxx_std_17)
# The SDK toolchain supplies a GCC search path unused by its own Clang.
target_compile_options(onagents_harness PRIVATE -Wall -Wextra -Werror
  -Wno-unused-command-line-argument -fvisibility=hidden)
target_include_directories(onagents_harness PRIVATE "${ROOT}/crates/mobile/include")
target_link_options(onagents_harness PRIVATE -Wl,--no-undefined -Wl,--exclude-libs,ALL)
target_link_libraries(onagents_harness PRIVATE "${ARCHIVE}" libace_napi.z.so dl m)
