cmake_minimum_required(VERSION 3.21)
project(duxplayer VERSION 0.1.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

# DUX_QT6_PREFIX may point at a locally extracted qt6-declarative-dev tree
# (apt download + dpkg -x) when the dev package is not installed system-wide.
if(DEFINED DUX_QT6_PREFIX)
    list(PREPEND CMAKE_PREFIX_PATH "${DUX_QT6_PREFIX}/usr/lib/x86_64-linux-gnu/cmake")
    include_directories(SYSTEM "${DUX_QT6_PREFIX}/usr/include/x86_64-linux-gnu/qt6")
    link_directories("${DUX_QT6_PREFIX}/usr/lib/x86_64-linux-gnu")
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Qml Quick OpenGL)

find_package(PkgConfig REQUIRED)
pkg_check_modules(MPV REQUIRED mpv)

set(PLUGIN_URI "DuxPlayer")
set(PLUGIN_TARGET_NAME "dplayer")

add_library(${PLUGIN_TARGET_NAME} SHARED
    mpvitem.cpp
    duxplayerplugin.cpp
)

target_include_directories(${PLUGIN_TARGET_NAME} PRIVATE ${MPV_INCLUDE_DIRS})
target_link_libraries(${PLUGIN_TARGET_NAME} PRIVATE
    Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::OpenGL
    ${MPV_LIBRARIES}
)
target_link_directories(${PLUGIN_TARGET_NAME} PRIVATE ${MPV_LIBRARY_DIRS})

# Layout expected by the QML engine: <import root>/DuxPlayer/{qmldir,libdplayer.so}
set(PLUGIN_OUT_DIR "${CMAKE_BINARY_DIR}/qml/${PLUGIN_URI}")
set_target_properties(${PLUGIN_TARGET_NAME} PROPERTIES
    LIBRARY_OUTPUT_DIRECTORY "${PLUGIN_OUT_DIR}"
    PREFIX "lib"
)

add_custom_command(TARGET ${PLUGIN_TARGET_NAME} POST_BUILD
    COMMAND ${CMAKE_COMMAND} -E copy "${CMAKE_CURRENT_SOURCE_DIR}/qmldir" "${PLUGIN_OUT_DIR}/qmldir"
)
