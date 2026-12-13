# Tessera module helper. OWNED BY CORE.
#
#   tessera_module(<name>
#       URI Tessera.<Name>                 # QML module URI (required)
#       [SINGLETONS Foo.qml Bar.qml]       # QML files that start with `pragma Singleton`
#       [DEPENDS Tessera.Services ...]     # QML modules imported. Tessera.* entries also LINK that
#                                          # module's C++ library (tessera_services) and its include dir
#       [LIBS Qt6::DBus]                   # extra C++ link libraries
#       [QT DBus Svg]                      # extra Qt6 components to find_package
#       [PLUGIN_SOURCE plugin/x.cpp PLUGIN_CLASS XPlugin]  # custom QQmlEngineExtensionPlugin (core only)
#   )
#
# Files are discovered automatically. A module owner MAY edit their own
# modules/<m>/CMakeLists.txt (DEPENDS/LIBS/QT/SINGLETONS); DEPENDS must follow
# the module DAG in AGENTS.md ("Module dependencies").
#   qml/*.qml, qml/*.js, *.qml  -> QML_FILES (always aliased to the module root,
#                                  so `qml/Foo.qml` is type `Foo`)
#   src/*.cpp, src/*.h          -> C++ backing library (use QML_ELEMENT etc.)
#   assets/**                   -> resources at qrc:/qt/qml/Tessera/<Name>/assets/...
#   tests/tst_*.qml             -> one ctest each, run by tessera-qmltest (offscreen, mock)
#   tests/tst_*.cpp             -> one QtTest executable + ctest each
#
# Every module builds:
#   tessera_<name>         shared backing library (build/lib)
#   tessera_<name>plugin   QML plugin + qmldir in build/qml/Tessera/<Name>/
#   tessera_<name>_qmllint qmllint target (cmake --build build --target tessera_<name>_qmllint)

# Input method of the test processes. The package build's check sets "none" under QEMU, where the
# virtual keyboard's Hunspell input method drops all but the first synthetic key of a keyClick
# sequence. Tests of the keyboard itself use TESSERA_TEST_VKB_ENV, which always has it.
set(TESSERA_TEST_IM_MODULE "qtvirtualkeyboard" CACHE STRING "QT_IM_MODULE for tests (qtvirtualkeyboard or none)")
set(TESSERA_TEST_ENV
    "QT_QPA_PLATFORM=offscreen"
    "TESSERA_MOCK=1"
    "TESSERA_EPHEMERAL=1"
    "TESSERA_FAKE_TIME=2026-06-01T10:30:00"
    "QT_IM_MODULE=${TESSERA_TEST_IM_MODULE}"
    "QT_QUICK_CONTROLS_STYLE=Basic"
    "QT_FORCE_STDERR_LOGGING=1"
    "QML_IMPORT_PATH=${TESSERA_QML_DIR}"
    "TESSERA_QML_DIR=${TESSERA_QML_DIR}"
    "TESSERA_SOURCE_DIR=${CMAKE_SOURCE_DIR}"
)
set(TESSERA_TEST_VKB_ENV ${TESSERA_TEST_ENV} "QT_IM_MODULE=qtvirtualkeyboard")
# Any QML/Qt warning printed during a test fails it (quality bar: no QML warnings).
# Use TestCase.ignoreWarning() / QTest::ignoreMessage() for intentional ones.
set(TESSERA_TEST_FAIL_REGEX "QWARN|QCRITICAL|QFATAL|\\.qml:[0-9]+|Binding loop|ReferenceError|TypeError")

function(tessera_module name)
    cmake_parse_arguments(PARSE_ARGV 1 ARG "" "URI;PLUGIN_SOURCE;PLUGIN_CLASS" "SINGLETONS;DEPENDS;LIBS;QT")
    if(NOT ARG_URI)
        message(FATAL_ERROR "tessera_module(${name}): URI is required")
    endif()
    if(ARG_QT)
        find_package(Qt6 REQUIRED COMPONENTS ${ARG_QT})
    endif()

    set(target tessera_${name})
    set(src "${CMAKE_CURRENT_SOURCE_DIR}")
    string(REPLACE "." "/" uri_path "${ARG_URI}")

    file(GLOB qml_files CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/*.qml" "${src}/qml/*.qml" "${src}/qml/*.js")
    file(GLOB cpp_files CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/src/*.cpp" "${src}/src/*.h")
    file(GLOB_RECURSE asset_files CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/assets/*")
    list(SORT qml_files)
    list(SORT cpp_files)

    foreach(f IN LISTS qml_files)
        get_filename_component(base "${f}" NAME)
        set_source_files_properties("${f}" PROPERTIES QT_RESOURCE_ALIAS "${base}")
        if(base IN_LIST ARG_SINGLETONS)
            set_source_files_properties("${f}" PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
        endif()
    endforeach()

    set(plugin_args)
    if(ARG_PLUGIN_SOURCE)
        # Not optional: initializeEngine() must run even when the backing library is linked.
        set(plugin_args NO_GENERATE_PLUGIN_SOURCE NO_PLUGIN_OPTIONAL CLASS_NAME ${ARG_PLUGIN_CLASS})
    endif()

    qt_add_library(${target} SHARED)
    qt_add_qml_module(${target}
        URI ${ARG_URI}
        VERSION 1.0
        OUTPUT_DIRECTORY "${TESSERA_QML_DIR}/${uri_path}"
        QML_FILES ${qml_files}
        SOURCES ${cpp_files}
        RESOURCES ${asset_files}
        DEPENDENCIES QtQuick ${ARG_DEPENDS}
        ${plugin_args}
    )
    if(ARG_PLUGIN_SOURCE)
        target_sources(${target}plugin PRIVATE ${ARG_PLUGIN_SOURCE})
        target_link_libraries(${target}plugin PRIVATE Qt6::Qml Qt6::Quick)
    endif()

    # Globbed sources + AUTOMOC: when the C++ file list changes (a new class, or a
    # rebase that brought one in), CMake re-runs but the AUTOGEN step only depends
    # on the files moc scanned last time, so a new Q_OBJECT header would never be
    # moc'ed ("X is not a type", "undefined reference to vtable"). Force AUTOGEN
    # to re-scan whenever the list differs from the previous configure.
    # (AUTOGEN_TARGET_DEPENDS does not help: it is only an order-only dependency.)
    set(_srcstamp "${CMAKE_CURRENT_BINARY_DIR}/${target}_sources.stamp")
    set(_oldlist "")
    if(EXISTS "${_srcstamp}")
        file(READ "${_srcstamp}" _oldlist)
    endif()
    if(NOT _oldlist STREQUAL "${cpp_files}")
        file(REMOVE "${CMAKE_CURRENT_BINARY_DIR}/${target}_autogen/timestamp")
        file(WRITE "${_srcstamp}" "${cpp_files}")
    endif()

    target_include_directories(${target} PUBLIC "$<BUILD_INTERFACE:${src}/src>")
    target_link_libraries(${target} PUBLIC Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)
    if(NOT name STREQUAL "core")
        target_link_libraries(${target} PUBLIC tessera_core)
    endif()
    if(ARG_LIBS)
        target_link_libraries(${target} PUBLIC ${ARG_LIBS})
    endif()
    # Build imported Tessera modules first so qmlcachegen/qmllint see their types,
    # and link their C++ library so `#include "flashlight.h"` etc. just works.
    foreach(dep IN LISTS ARG_DEPENDS)
        if(dep MATCHES "^Tessera\\.(.+)$")
            string(TOLOWER "${CMAKE_MATCH_1}" dep_name)
            if(NOT dep_name STREQUAL name)
                add_dependencies(${target} tessera_${dep_name})
                if(NOT dep_name STREQUAL "core")
                    target_link_libraries(${target} PUBLIC tessera_${dep_name})
                endif()
            endif()
        endif()
    endforeach()

    install(TARGETS ${target} LIBRARY DESTINATION "${TESSERA_INSTALL_LIBDIR}")
    install(TARGETS ${target}plugin LIBRARY DESTINATION "${TESSERA_INSTALL_QMLDIR}/${uri_path}")
    install(DIRECTORY "${TESSERA_QML_DIR}/${uri_path}/" DESTINATION "${TESSERA_INSTALL_QMLDIR}/${uri_path}"
            FILES_MATCHING PATTERN "qmldir" PATTERN "*.qmltypes")

    if(TESSERA_BUILD_TESTS)
        tessera_register_tests(${name} ${target})
    endif()
endfunction()

# The environment of a QML test file: TESSERA_TEST_ENV, plus TESSERA_FAKE_CAPS from a line
# "// TESSERA_FAKE_CAPS: camera=0,proximity=0" in the file, so a test can run as a phone without that
# hardware (docs/DEVICE.md, "Missing hardware"). Result in the variable named by `out` (parent scope).
function(tessera_qml_test_env out file)
    set(env ${TESSERA_TEST_ENV})
    file(STRINGS "${file}" caps_line REGEX "^// TESSERA_FAKE_CAPS: " LIMIT_COUNT 1)
    if(caps_line)
        string(REGEX REPLACE "^// TESSERA_FAKE_CAPS: *" "" caps "${caps_line}")
        list(APPEND env "TESSERA_FAKE_CAPS=${caps}")
    endif()
    set(${out} "${env}" PARENT_SCOPE)
endfunction()

function(tessera_register_tests name target)
    set(src "${CMAKE_CURRENT_SOURCE_DIR}")
    file(GLOB qml_tests CONFIGURE_DEPENDS "${src}/tests/tst_*.qml")
    foreach(t IN LISTS qml_tests)
        get_filename_component(tname "${t}" NAME_WE)
        add_test(NAME "${name}.${tname}"
                 COMMAND tessera-qmltest -input "${t}" -import "${TESSERA_QML_DIR}")
        tessera_qml_test_env(_test_env "${t}")
        # The timeout is a hang guard, not a speed budget: the longest files (homescreen,
        # appswitcher, notifications) take 95-110 s on an idle host and more on a loaded one.
        set_tests_properties("${name}.${tname}" PROPERTIES
            LABELS "${name};qml"
            ENVIRONMENT "${_test_env}"
            FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
            TIMEOUT 300)
    endforeach()

    file(GLOB cpp_tests CONFIGURE_DEPENDS "${src}/tests/tst_*.cpp")
    foreach(t IN LISTS cpp_tests)
        get_filename_component(tname "${t}" NAME_WE)
        set(exe "${target}_${tname}")
        add_executable(${exe} "${t}")
        set_target_properties(${exe} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests")
        target_link_libraries(${exe} PRIVATE Qt6::Test ${target})
        # QFINDTESTDATA must not depend on __FILE__ (relative under ccache's
        # BASEDIR): point Qt's test source dir at tests/ (fixtures live there).
        set_target_properties(${exe} PROPERTIES QT_SKIP_DEFAULT_TESTCASE_DIRS TRUE)
        target_compile_definitions(${exe} PRIVATE
            QT_TESTCASE_SOURCEDIR="${src}/tests" QT_TESTCASE_BUILDDIR="${CMAKE_CURRENT_BINARY_DIR}")
        add_test(NAME "${name}.${tname}" COMMAND ${exe})
        set_tests_properties("${name}.${tname}" PROPERTIES
            LABELS "${name};cpp"
            ENVIRONMENT "${TESSERA_TEST_ENV}"
            FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
            TIMEOUT 120)
    endforeach()
endfunction()
