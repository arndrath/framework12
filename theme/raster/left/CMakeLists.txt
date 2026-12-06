cmake_minimum_required(VERSION 3.22)
project(raster-left LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 REQUIRED COMPONENTS Gui DBus Quick)
find_package(LayerShellQt REQUIRED)

add_executable(raster-left main.cpp raster-left.qrc)
target_link_libraries(raster-left PRIVATE Qt6::Gui Qt6::DBus Qt6::Quick LayerShellQt::Interface)
