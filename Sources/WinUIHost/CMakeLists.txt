cmake_minimum_required(VERSION 3.24)
project(CrossSwiftUIWinUI LANGUAGES CXX)

if(NOT WIN32)
  message(FATAL_ERROR "CrossSwiftUIWinUI can only be built on Windows.")
endif()

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# Locate Windows App SDK NuGet package (1.6+ all-in-one layout with winmd + lib + include).
set(WINAPPSDK_DIR "" CACHE PATH "Path to unpacked Microsoft.WindowsAppSDK NuGet package")
if(NOT WINAPPSDK_DIR)
  set(_nuget_root "$ENV{USERPROFILE}/.nuget/packages/microsoft.windowsappsdk")
  file(GLOB _candidates LIST_DIRECTORIES true "${_nuget_root}/1.6.*" "${_nuget_root}/1.7.*")
  list(SORT _candidates ORDER DESCENDING)
  foreach(_dir IN LISTS _candidates)
    if(EXISTS "${_dir}/lib/uap10.0/Microsoft.UI.Xaml.winmd"
       AND EXISTS "${_dir}/lib/win10-x64/Microsoft.WindowsAppRuntime.Bootstrap.lib")
      set(WINAPPSDK_DIR "${_dir}")
      break()
    endif()
  endforeach()
endif()

if(NOT WINAPPSDK_DIR OR NOT EXISTS "${WINAPPSDK_DIR}/lib/uap10.0/Microsoft.UI.Xaml.winmd")
  message(FATAL_ERROR
    "Could not find Microsoft.WindowsAppSDK package with lib/uap10.0/Microsoft.UI.Xaml.winmd. "
    "Pass -DWINAPPSDK_DIR=<path> (e.g. %USERPROFILE%/.nuget/packages/microsoft.windowsappsdk/1.6.250602001).")
endif()

message(STATUS "Using Windows App SDK: ${WINAPPSDK_DIR}")

# Locate Windows SDK and cppwinrt.exe
get_filename_component(_winsdk_root "[HKEY_LOCAL_MACHINE\\SOFTWARE\\Microsoft\\Windows Kits\\Installed Roots;KitsRoot10]" ABSOLUTE)
if(NOT EXISTS "${_winsdk_root}/bin")
  set(_winsdk_root "C:/Program Files (x86)/Windows Kits/10")
endif()

file(GLOB _sdk_versions LIST_DIRECTORIES true "${_winsdk_root}/bin/10.0.*")
list(SORT _sdk_versions ORDER DESCENDING)
set(CPPWINRT_EXE "")
set(WINSDK_VERSION "")
foreach(_ver_dir IN LISTS _sdk_versions)
  if(EXISTS "${_ver_dir}/x64/cppwinrt.exe")
    set(CPPWINRT_EXE "${_ver_dir}/x64/cppwinrt.exe")
    get_filename_component(WINSDK_VERSION "${_ver_dir}" NAME)
    break()
  endif()
endforeach()

if(NOT CPPWINRT_EXE)
  message(FATAL_ERROR "cppwinrt.exe not found in Windows 10/11 SDK (${_winsdk_root}/bin).")
endif()

message(STATUS "Using Windows SDK ${WINSDK_VERSION} and ${CPPWINRT_EXE}")

# Generate C++/WinRT projection headers for Windows SDK + Windows App SDK into build/generated.
set(GEN_DIR "${CMAKE_CURRENT_BINARY_DIR}/generated")
set(GEN_STAMP "${GEN_DIR}/.cppwinrt_stamp")

set(_winmd_inputs
  "${_winsdk_root}/UnionMetadata/${WINSDK_VERSION}/Windows.winmd"
)
file(GLOB_RECURSE _wasdk_winmds "${WINAPPSDK_DIR}/lib/*.winmd")
list(APPEND _winmd_inputs ${_wasdk_winmds})

set(_webview2_winmd "" CACHE FILEPATH "Optional path to Microsoft.Web.WebView2.Core.winmd")
if(NOT _webview2_winmd)
  file(GLOB _wv2_candidates "$ENV{USERPROFILE}/.nuget/packages/microsoft.web.webview2/*/lib/Microsoft.Web.WebView2.Core.winmd")
  list(SORT _wv2_candidates ORDER DESCENDING)
  if(_wv2_candidates)
    list(GET _wv2_candidates 0 _webview2_winmd)
  endif()
endif()
if(_webview2_winmd AND EXISTS "${_webview2_winmd}")
  list(APPEND _winmd_inputs "${_webview2_winmd}")
endif()

if(NOT EXISTS "${GEN_STAMP}")
  message(STATUS "Generating C++/WinRT projection headers into ${GEN_DIR} ...")
  file(MAKE_DIRECTORY "${GEN_DIR}")
  set(_cppwinrt_args)
  foreach(_w IN LISTS _winmd_inputs)
    if(EXISTS "${_w}")
      list(APPEND _cppwinrt_args -in "${_w}")
    endif()
  endforeach()
  execute_process(
    COMMAND "${CPPWINRT_EXE}" ${_cppwinrt_args} -out "${GEN_DIR}"
    RESULT_VARIABLE _cppwinrt_rc
  )
  if(NOT _cppwinrt_rc EQUAL 0)
    message(FATAL_ERROR "cppwinrt.exe failed with exit code ${_cppwinrt_rc}")
  endif()
  file(WRITE "${GEN_STAMP}" "generated\n")
endif()

set(_arch "x64")
if(CMAKE_SYSTEM_PROCESSOR MATCHES "ARM64|arm64")
  set(_arch "arm64")
endif()

add_library(CrossSwiftUIWinUI SHARED
  WinUIHost.cpp
)

target_precompile_headers(CrossSwiftUIWinUI PRIVATE pch.h)

target_include_directories(CrossSwiftUIWinUI PRIVATE
  "${CMAKE_CURRENT_SOURCE_DIR}/../CSwiftUIWinUI/include"
  "${GEN_DIR}"
  "${WINAPPSDK_DIR}/include"
)

target_compile_definitions(CrossSwiftUIWinUI PRIVATE
  WIN32_LEAN_AND_MEAN
  NOMINMAX
  UNICODE
  _UNICODE
)

if(MSVC)
  target_compile_options(CrossSwiftUIWinUI PRIVATE /bigobj /EHsc /await:strict /W3 /utf-8)
endif()

target_link_libraries(CrossSwiftUIWinUI PRIVATE
  "${WINAPPSDK_DIR}/lib/win10-${_arch}/Microsoft.WindowsAppRuntime.Bootstrap.lib"
  "${WINAPPSDK_DIR}/lib/win10-${_arch}/Microsoft.WindowsAppRuntime.lib"
  windowsapp
  ole32
  user32
)

# Copy Microsoft.WindowsAppRuntime.Bootstrap.dll alongside CrossSwiftUIWinUI.dll if present.
file(GLOB_RECURSE _bootstrap_dll "${WINAPPSDK_DIR}/runtimes/win-${_arch}/native/Microsoft.WindowsAppRuntime.Bootstrap.dll")
if(_bootstrap_dll)
  list(GET _bootstrap_dll 0 _bootstrap_dll_path)
  add_custom_command(TARGET CrossSwiftUIWinUI POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      "${_bootstrap_dll_path}"
      "$<TARGET_FILE_DIR:CrossSwiftUIWinUI>/Microsoft.WindowsAppRuntime.Bootstrap.dll"
  )
endif()
