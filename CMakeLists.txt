cmake_minimum_required(VERSION 3.24)
project(tessera VERSION 0.1.0 LANGUAGES CXX
        DESCRIPTION "Touch-first mobile shell and Wayland compositor for postmarketOS")

# ---------------------------------------------------------------------------
# Tessera root build file. OWNED BY CORE. Swarm agents never edit this file:
# modules under modules/<name>/ are discovered automatically (see bottom).
# ---------------------------------------------------------------------------

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)
if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE RelWithDebInfo CACHE STRING "Build type" FORCE)
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS
    Core Gui Qml Quick QuickControls2 DBus Svg Test QuickTest WaylandCompositor)
qt_standard_project_setup(REQUIRES 6.8)

include(GNUInstallDirs)

option(TESSERA_WERROR "Treat compiler warnings as errors" OFF)
option(TESSERA_BUILD_TESTS "Build and register tests" ON)

set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
set(CMAKE_LIBRARY_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/lib")
set(TESSERA_QML_DIR "${CMAKE_BINARY_DIR}/qml")
set(QT_QML_OUTPUT_DIRECTORY "${TESSERA_QML_DIR}")
set(TESSERA_INSTALL_LIBDIR "${CMAKE_INSTALL_LIBDIR}/tessera")
set(TESSERA_INSTALL_QMLDIR "${TESSERA_INSTALL_LIBDIR}/qml")
set(CMAKE_INSTALL_RPATH "${CMAKE_INSTALL_PREFIX}/${TESSERA_INSTALL_LIBDIR}")

add_compile_options(-Wall -Wextra)
if(TESSERA_WERROR)
    add_compile_options(-Werror)
endif()

if(TESSERA_BUILD_TESTS)
    enable_testing()
    # No trademarked names of the reference platform in code/assets (AGENTS.md, Legal).
    add_test(NAME legal.names COMMAND "${CMAKE_SOURCE_DIR}/scripts/check-names.sh")
    # Modules write only the ShellState properties their README "Writes:" line lists.
    add_test(NAME legal.shellstate_writes COMMAND "${CMAKE_SOURCE_DIR}/scripts/check-shellstate-writes.sh")
    set_tests_properties(legal.names legal.shellstate_writes PROPERTIES LABELS "legal")
    # The privileged Android setup helper's stdout / exit-code contract (fake waydroid).
    add_test(NAME packaging.android_setup
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/android/tests/android_setup_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/android/tessera-android-setup")
    set_tests_properties(packaging.android_setup PROPERTIES LABELS "packaging" TIMEOUT 120)
    # The image download behind it: resume, stall timeout, retries, line-by-line progress
    # (a fake waydroid package and a local HTTP server that misbehaves).
    find_program(TESSERA_PYTHON3 python3)
    if(TESSERA_PYTHON3)
        add_test(NAME packaging.android_download
                 COMMAND "${TESSERA_PYTHON3}" "${CMAKE_SOURCE_DIR}/packaging/android/tests/waydroid_init_test.py"
                         "${CMAKE_SOURCE_DIR}/packaging/android/tessera-waydroid-init")
        set_tests_properties(packaging.android_download PROPERTIES LABELS "packaging" TIMEOUT 180)
    endif()
    add_test(NAME packaging.session_boost
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/session_boost_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/postmarketos-ui-tessera/tessera-session-boost")
    set_tests_properties(packaging.session_boost PROPERTIES LABELS "packaging" TIMEOUT 60)
    add_test(NAME packaging.time_sync
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/time_sync_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/postmarketos-ui-tessera/tessera-time-sync")
    set_tests_properties(packaging.time_sync PROPERTIES LABELS "packaging" TIMEOUT 60)
endif()

include(cmake/Tessera.cmake)

# Core first (everything depends on it), then every module directory that has
# a CMakeLists.txt. Adding a module = creating modules/<name>/CMakeLists.txt.
add_subdirectory(modules/core)
file(GLOB TESSERA_MODULE_LISTS CONFIGURE_DEPENDS "${CMAKE_SOURCE_DIR}/modules/*/CMakeLists.txt")
list(SORT TESSERA_MODULE_LISTS)
foreach(module_list IN LISTS TESSERA_MODULE_LISTS)
    get_filename_component(module_dir "${module_list}" DIRECTORY)
    get_filename_component(module_name "${module_dir}" NAME)
    if(NOT module_name STREQUAL "core")
        add_subdirectory("${module_dir}")
    endif()
endforeach()

add_subdirectory(tools/testclient)  # before shell: sets TESSERA_HAVE_IDLECLIENT
add_subdirectory(shell)
add_subdirectory(tools/qmltest)
add_subdirectory(tools/shot)
add_subdirectory(apps)
