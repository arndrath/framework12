cmake_minimum_required(VERSION 3.22)
project(raster-rulers LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)

find_package(Qt6 REQUIRED COMPONENTS Gui DBus)
find_package(LayerShellQt REQUIRED)

add_executable(raster-rulers main.cpp)
target_link_libraries(raster-rulers PRIVATE Qt6::Gui Qt6::DBus LayerShellQt::Interface)
