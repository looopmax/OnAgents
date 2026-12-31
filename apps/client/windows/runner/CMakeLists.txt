cmake_minimum_required(VERSION 3.14)
project(runner LANGUAGES CXX)

# Define the application target. To change its name, change BINARY_NAME in the
# top-level CMakeLists.txt, not the value here, or `flutter run` will no longer
# work.
#
# Any new source files that you add to the application should be added here.
add_executable(${BINARY_NAME} WIN32
  "flutter_window.cpp"
  "harness_pipe.cpp"
  "native_channels.cpp"
  "update_channels.cpp"
  "session_store.cpp"
  "main.cpp"
  "utils.cpp"
  "win32_window.cpp"
  "${FLUTTER_MANAGED_DIR}/generated_plugin_registrant.cc"
  "Runner.rc"
  "runner.exe.manifest"
)

# Apply the standard set of build settings. This can be removed for applications
# that need different build settings.
apply_standard_settings(${BINARY_NAME})

# Add preprocessor definitions for the build version.
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION=\"${FLUTTER_VERSION}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MAJOR=${FLUTTER_VERSION_MAJOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_MINOR=${FLUTTER_VERSION_MINOR}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_PATCH=${FLUTTER_VERSION_PATCH}")
target_compile_definitions(${BINARY_NAME} PRIVATE "FLUTTER_VERSION_BUILD=${FLUTTER_VERSION_BUILD}")

# Disable Windows macros that collide with C++ standard library functions.
target_compile_definitions(${BINARY_NAME} PRIVATE "NOMINMAX")

file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/../../pubspec.yaml" _pubspec_version REGEX "^version:")
string(REGEX REPLACE "^version:[ \t]*([0-9]+\\.[0-9]+\\.[0-9]+)\\+([0-9]+).*" "\\1" _version_name "${_pubspec_version}")
string(REGEX REPLACE "^version:[ \t]*([0-9]+\\.[0-9]+\\.[0-9]+)\\+([0-9]+).*" "\\2" _version_build "${_pubspec_version}")
if(NOT _version_name MATCHES "^[0-9]+\\.[0-9]+\\.[0-9]+$" OR NOT _version_build MATCHES "^[0-9]+$")
  set(_version_name "0.0.0")
  set(_version_build "0")
endif()
target_compile_definitions(${BINARY_NAME} PRIVATE "ONAGENTS_VERSION_NAME=\"${_version_name}\"")
target_compile_definitions(${BINARY_NAME} PRIVATE "ONAGENTS_VERSION_BUILD=${_version_build}")

# Add dependency libraries and include directories. Add any application-specific
# dependencies here.
target_link_libraries(${BINARY_NAME} PRIVATE flutter flutter_wrapper_app)
target_link_libraries(${BINARY_NAME} PRIVATE dwmapi advapi32 crypt32 shell32 ole32 uuid)
get_filename_component(ONAGENTS_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../.." ABSOLUTE)
target_include_directories(${BINARY_NAME} PRIVATE "${ONAGENTS_ROOT}/crates/mobile/include")
if(CMAKE_GENERATOR_PLATFORM MATCHES "^[Aa][Rr][Mm]64$")
  set(HOST_TRIPLE aarch64-pc-windows-msvc)
else()
  set(HOST_TRIPLE x86_64-pc-windows-msvc)
endif()
set(HOST_DIR "${CMAKE_BINARY_DIR}/rust")
set(HOST_EXE "${HOST_DIR}/${HOST_TRIPLE}/release/onagents-host.exe")
set(ONAGENTS_HOST_EXE "${HOST_EXE}" PARENT_SCOPE)
find_program(CARGO_BIN cargo)
if(NOT CARGO_BIN)
  message(FATAL_ERROR "Install Rust and make cargo available to Visual Studio")
endif()
# Build the process separately. The Flutter runner never links workspace
# storage or the Rust runtime into its own address space.
add_custom_target(onagents_harness
  COMMAND "${CMAKE_COMMAND}" -E env "CARGO_TARGET_DIR=${HOST_DIR}"
    "LIBSQLITE3_SYS_USE_PKG_CONFIG=0" "${CARGO_BIN}" build --locked --release
    --target "${HOST_TRIPLE}" -p onagents-host
  WORKING_DIRECTORY "${ONAGENTS_ROOT}"
  BYPRODUCTS "${HOST_EXE}"
  VERBATIM
)
add_dependencies(${BINARY_NAME} onagents_harness)
add_custom_command(TARGET ${BINARY_NAME} POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different
    "${HOST_EXE}" "$<TARGET_FILE_DIR:${BINARY_NAME}>/onagents-host.exe" VERBATIM
)
target_include_directories(${BINARY_NAME} PRIVATE "${CMAKE_SOURCE_DIR}")

# Run the Flutter tool portions of the build. This must not be removed.
add_dependencies(${BINARY_NAME} flutter_assemble)
