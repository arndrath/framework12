cmake_minimum_required(VERSION 3.22)
project(raster-left LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)

find_package(Qt6 REQUIRED COMPONENTS Gui DBus Quick)
find_package(LayerShellQt REQUIRED)
find_package(KF6I18n REQUIRED)
find_package(KF6Config REQUIRED)
find_package(KF6CoreAddons REQUIRED)

add_executable(raster-left main.cpp ruler.h raster-left.qrc)
target_link_libraries(raster-left PRIVATE Qt6::Gui Qt6::DBus Qt6::Quick LayerShellQt::Interface KF6::I18n KF6::I18nQml KF6::ConfigCore KF6::CoreAddons)
