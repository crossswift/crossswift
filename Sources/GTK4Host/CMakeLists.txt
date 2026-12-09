cmake_minimum_required(VERSION 3.20)
project(CrossSwiftUIGTK4 LANGUAGES CXX C)

if(NOT UNIX OR APPLE)
  message(FATAL_ERROR "CrossSwiftUIGTK4 can only be built on Linux.")
endif()

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK4 REQUIRED IMPORTED_TARGET gtk4)

# 1. Direct in-process shared library (used when no GTK 2/3 symbols are loaded in the process)
add_library(CrossSwiftUIGTK4 SHARED
  GTK4Host.cpp
)

target_include_directories(CrossSwiftUIGTK4 PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../CSwiftUIGTK4/include"
)

target_link_libraries(CrossSwiftUIGTK4 PRIVATE
  PkgConfig::GTK4
)

# 2. Isolated pure-GTK4 host executable (used transparently when an external library links GTK 2/3
# in the Swift host process, since GTK 4 forbids GTK 2/3 symbols in the same process).
add_executable(CrossSwiftUIGTK4Host
  GTK4Host.cpp
  GTK4HostMain.cpp
)

target_include_directories(CrossSwiftUIGTK4Host PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../CSwiftUIGTK4/include"
)

target_link_libraries(CrossSwiftUIGTK4Host PRIVATE
  PkgConfig::GTK4
)
