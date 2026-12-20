cmake_minimum_required(VERSION 3.24)
project(GtaModsPlugin LANGUAGES CXX)
if(NOT MSVC OR NOT CMAKE_VS_PLATFORM_NAME STREQUAL "x64")
    message(FATAL_ERROR "Use Visual Studio with MSVC for Windows x64")
endif()

find_package(VISE 0.1 CONFIG REQUIRED PATHS "${VISE_SDK}/lib/cmake/VISE" NO_DEFAULT_PATH)
add_library(plugin MODULE plugin.cpp)
target_link_libraries(plugin PRIVATE vise::sdk_cpp)
target_compile_features(plugin PRIVATE cxx_std_20)
target_compile_options(plugin PRIVATE /W4 /EHsc /utf-8 /permissive-)
set_target_properties(plugin PROPERTIES
    OUTPUT_NAME "PhaseOnePad" PREFIX "" SUFFIX ".asi"
    MSVC_RUNTIME_LIBRARY "MultiThreaded$<$<CONFIG:Debug>:Debug>")

add_executable(PhaseOnePadCheck EXCLUDE_FROM_ALL pad_check.cpp)
target_link_libraries(PhaseOnePadCheck PRIVATE vise::sdk_cpp)
target_compile_features(PhaseOnePadCheck PRIVATE cxx_std_20)
