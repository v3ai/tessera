cmake_minimum_required(VERSION 3.24)
project(tessera VERSION 0.7.5 LANGUAGES CXX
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
    # JS-free QML: no file may gain imperative JavaScript (AGENTS.md, issue #21).
    add_test(NAME legal.js_ratchet COMMAND "${CMAKE_SOURCE_DIR}/scripts/check-js.sh")
    # One codebase for every phone: no phone/SoC/GPU names or panel numbers in logic (docs/DEVICE.md).
    add_test(NAME legal.device_literals COMMAND "${CMAKE_SOURCE_DIR}/scripts/check-device-literals.sh")
    set_tests_properties(legal.names legal.shellstate_writes legal.js_ratchet legal.device_literals
                         PROPERTIES LABELS "legal")
    add_test(NAME packaging.session_boost
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/session_boost_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/postmarketos-ui-tessera/tessera-session-boost")
    set_tests_properties(packaging.session_boost PROPERTIES LABELS "packaging" TIMEOUT 60)
    # tessera-boostd (interaction and launch boost helper) against a fake cgroup/devfreq tree.
    add_test(NAME packaging.boostd
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/boostd_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/tessera-boostd/tessera-boostd.c")
    # "timing": wall-clock windows of 100-300 ms; not run under QEMU (it passed there once, see the commit message).
    set_tests_properties(packaging.boostd PROPERTIES LABELS "packaging;timing" TIMEOUT 120 SKIP_RETURN_CODE 77)
    add_test(NAME packaging.time_sync
             COMMAND sh "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/time_sync_test.sh"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/postmarketos-ui-tessera/tessera-time-sync")
    set_tests_properties(packaging.time_sync PROPERTIES LABELS "packaging" TIMEOUT 60)
    # libcamera software ISP tuning files, sensor helper patches and APKBUILD (phone camera sensors).
    add_test(NAME packaging.libcamera_tuning
             COMMAND sh -c "command -v python3 >/dev/null || exit 77; exec python3 -I \"$0\" \"$1\""
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/libcamera_tuning_test.py"
                     "${CMAKE_SOURCE_DIR}/packaging/pmos/libcamera")
    set_tests_properties(packaging.libcamera_tuning PROPERTIES LABELS "packaging;app.camera" TIMEOUT 60
                         SKIP_RETURN_CODE 77)
    # Device census and profiles: schema, invariants, generated profiles in sync with devices.yaml.
    find_package(Python3 COMPONENTS Interpreter)
    if(Python3_FOUND)
        add_test(NAME devices.census COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/scripts/devices-check.py")
        add_test(NAME devices.profiles COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/packaging/devices/tests/profiles_test.py")
        add_test(NAME devices.profiles_in_sync COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/scripts/devices-profiles.py" --check)
        # The tester issue form's device dropdown is generated from devices.yaml.
        add_test(NAME devices.issue_template_in_sync COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/scripts/devices-issue-template.py" --check)
        set_tests_properties(devices.census devices.profiles devices.profiles_in_sync devices.issue_template_in_sync PROPERTIES LABELS "devices" TIMEOUT 60)
        # publish-repo.sh refuses packages not signed by the Vera key: the checker itself.
        add_test(NAME packaging.apk_verify_sig COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/packaging/pmos/tests/apk_verify_sig_test.py")
        set_tests_properties(packaging.apk_verify_sig PROPERTIES LABELS "packaging" TIMEOUT 60)
        # The website (site/, GitHub Pages): data, web installer plans, the files it copies.
        add_test(NAME site.build COMMAND "${Python3_EXECUTABLE}" "${CMAKE_SOURCE_DIR}/scripts/site-build.py" --check)
        set_tests_properties(site.build PROPERTIES LABELS "site" TIMEOUT 60)
    endif()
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

add_subdirectory(tools/appimage)
add_subdirectory(tools/testclient)  # before shell: sets TESSERA_HAVE_IDLECLIENT
add_subdirectory(shell)
add_subdirectory(tools/qmltest)
add_subdirectory(tools/shot)
add_subdirectory(apps)
if(TESSERA_BUILD_TESTS)
    add_subdirectory(site/tests)
endif()
