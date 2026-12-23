cmake_minimum_required(VERSION 3.16)
project(SwiftRuntimeProbe LANGUAGES CXX)

set(SWIFT_INPUTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../../.build/runtime")
set(NATIVEAPI_SWIFT_PATH "$ENV{NATIVEAPI_SWIFT_PATH}")
if(NOT NATIVEAPI_SWIFT_PATH)
  get_filename_component(NATIVEAPI_SWIFT_PATH
    "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../../nativeapi/bindings/swift" ABSOLUTE)
endif()
add_subdirectory("${NATIVEAPI_SWIFT_PATH}/ohos" nativeapi-swift-ohos)

if(DEFINED ENV{CROSS_PROBE_ONLY} AND "$ENV{CROSS_PROBE_ONLY}" STREQUAL "1")
  add_library(swiftprobe SHARED probe.cpp arkui_probe.cpp gallery_host.cpp canvas_slice.cpp "${SWIFT_INPUTS}/Probe.o"
    "${SWIFT_INPUTS}/CrossSwiftUIRuntime.o")
else()
  add_library(swiftprobe SHARED probe.cpp arkui_probe.cpp gallery_host.cpp canvas_slice.cpp "${SWIFT_INPUTS}/Probe.o"
    "${SWIFT_INPUTS}/CrossSwiftUIRuntime.o" "${SWIFT_INPUTS}/SwiftUI.o" "${SWIFT_INPUTS}/FluentIcons.o"
    "${SWIFT_INPUTS}/DazzUI.o")
endif()
target_compile_features(swiftprobe PRIVATE cxx_std_17)
target_link_options(swiftprobe PRIVATE -Wl,--no-undefined -Wl,--exclude-libs,ALL)
nativeapi_target_link_swift_ohos(swiftprobe "${SWIFT_INPUTS}")

# Optional engine slice: link PhotoCraft's C ABI so the SwiftUI-owned
# XComponent can be painted by the real engine instead of a color fill.
# Off by default; the plain probe stays dependency-free.
if(DEFINED ENV{CROSS_PROBE_ENGINE} AND "$ENV{CROSS_PROBE_ENGINE}" STREQUAL "1")
  target_compile_definitions(swiftprobe PRIVATE CROSS_PROBE_ENGINE=1)
  set(PHOTOCRAFT_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../../../../../../photocraft")
  target_include_directories(swiftprobe PRIVATE "${PHOTOCRAFT_ROOT}/mobile/ffi/include")
  target_link_directories(swiftprobe PRIVATE "${PHOTOCRAFT_ROOT}/mobile/harmony/entry/libs/arm64-v8a")
  target_link_libraries(swiftprobe PRIVATE photocraft_mobile_ffi)
endif()
if(EXISTS "${SWIFT_INPUTS}/libswiftObservation.a")
  target_link_libraries(swiftprobe PRIVATE "${SWIFT_INPUTS}/libswiftObservation.a")
endif()
target_link_libraries(swiftprobe PRIVATE
  libace_napi.z.so
  ace_ndk.z
  native_drawing
  native_buffer
  native_window
  c++_shared
  uv
  dl
  m
)
