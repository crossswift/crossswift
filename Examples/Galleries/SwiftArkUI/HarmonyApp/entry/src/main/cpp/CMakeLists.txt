cmake_minimum_required(VERSION 3.16)
project(swiftarkuimvp LANGUAGES C CXX)

set(SWIFT_INPUTS "${CMAKE_CURRENT_SOURCE_DIR}/../../../../runtime")

add_library(swiftarkuimvp SHARED
  SwiftArkUINapiShim.cpp
  "${SWIFT_INPUTS}/CrossNativeToolkitCore.o"
  "${SWIFT_INPUTS}/SwiftArkUI.o"
  "${SWIFT_INPUTS}/SwiftArkUIHarmony.o"
  "${SWIFT_INPUTS}/SwiftArkUIGalleryApp.o"
  "${SWIFT_INPUTS}/swiftrt.o"
)

target_compile_features(swiftarkuimvp PRIVATE cxx_std_17)
target_link_options(swiftarkuimvp PRIVATE
  -Wl,--no-undefined
  -Wl,--exclude-libs,ALL
  -Wl,--gc-sections
)

target_link_libraries(swiftarkuimvp PRIVATE
  -Wl,--start-group
  "${SWIFT_INPUTS}/libswiftCore.a"
  "${SWIFT_INPUTS}/libswift_Concurrency.a"
  "${SWIFT_INPUTS}/libswift_StringProcessing.a"
  "${SWIFT_INPUTS}/libswift_RegexParser.a"
  "${SWIFT_INPUTS}/libswiftMusl.a"
  "${SWIFT_INPUTS}/libswiftSynchronization.a"
  "${SWIFT_INPUTS}/libswiftDispatch.a"
  "${SWIFT_INPUTS}/libdispatch.a"
  "${SWIFT_INPUTS}/libBlocksRuntime.a"
  "${SWIFT_INPUTS}/libc++.a"
  "${SWIFT_INPUTS}/libc++abi.a"
  -Wl,--end-group
  libace_napi.z.so
  c++_shared
  dl
  m
)
