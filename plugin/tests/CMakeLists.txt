cmake_minimum_required(VERSION 3.19)
project(caelestia-lyrics-tests LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Core Test)
qt_standard_project_setup()

set(LYRICS_SRC "${CMAKE_CURRENT_SOURCE_DIR}/../src/Caelestia/Services")

add_executable(tst_lyrics
    tst_lyrics.cpp
    ${LYRICS_SRC}/lyricsmodel.cpp
    ${LYRICS_SRC}/lyriccapability.cpp
    ${LYRICS_SRC}/lyricsparsers.cpp
    ${LYRICS_SRC}/lyricsfetch.cpp
    ${LYRICS_SRC}/lyricsprefs.cpp
    ${LYRICS_SRC}/lyricscache.cpp
    ${LYRICS_SRC}/lyricstranslate.cpp
)

# lyricstranslate.cpp pulls in Qt Network; the parsers and cache only need Core.
find_package(Qt6 REQUIRED COMPONENTS Network Concurrent)

target_include_directories(tst_lyrics PRIVATE "${LYRICS_SRC}")
target_link_libraries(tst_lyrics PRIVATE Qt6::Core Qt6::Network Qt6::Concurrent Qt6::Test)

enable_testing()
add_test(NAME lyrics COMMAND tst_lyrics)
