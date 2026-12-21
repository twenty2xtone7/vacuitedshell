cmake_minimum_required(VERSION 3.19)
project(better-lyrics-token LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Widgets WebEngineWidgets)

add_executable(better-lyrics-token main.cpp)
target_link_libraries(better-lyrics-token PRIVATE Qt6::Widgets Qt6::WebEngineWidgets)

install(TARGETS better-lyrics-token RUNTIME DESTINATION "${INSTALL_LIBDIR}")
