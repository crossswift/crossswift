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

add_library(CrossSwiftUIGTK4 SHARED
  GTK4Host.cpp
)

target_include_directories(CrossSwiftUIGTK4 PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../CSwiftUIGTK4/include"
)

target_link_libraries(CrossSwiftUIGTK4 PRIVATE
  PkgConfig::GTK4
)
