# Cross-module integration tests ("seams"): apps against the shell's modules, over real files, a
# private D-Bus session and real processes where that is possible. See docs/INTEGRATION.md.
#
#   tessera_seam_test(<name> SOURCES a.cpp ... LIBS tessera_x ... [NO_MOCK])
#
# registers ctest "seam.<name>" (label seam). NO_MOCK drops TESSERA_MOCK from the environment
# (the code under test must take its real paths). Only libraries without clashing exported
# symbols may share one executable (Phone and Contacts both define ContactStore: they never do);
# a test needing both talks to a helper process instead (tessera_seam_helper).

function(tessera_seam_test name)
    cmake_parse_arguments(ARG "NO_MOCK" "" "SOURCES;LIBS;DEFS" ${ARGN})
    set(exe tessera_seam_${name})
    add_executable(${exe} ${ARG_SOURCES})
    set_target_properties(${exe} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests")
    target_link_libraries(${exe} PRIVATE Qt6::Test Qt6::Qml Qt6::DBus ${ARG_LIBS})
    target_compile_definitions(${exe} PRIVATE
        TESSERA_SOURCE_DIR="${CMAKE_SOURCE_DIR}"
        TESSERA_APPS_DESKTOP_DIR="${CMAKE_BINARY_DIR}/share/applications"
        TESSERA_BIN_DIR="${CMAKE_BINARY_DIR}/bin"
        TESSERA_TESTS_DIR="${CMAKE_BINARY_DIR}/tests"
        ${ARG_DEFS})
    set(env "${TESSERA_TEST_ENV}")
    if(ARG_NO_MOCK)
        list(FILTER env EXCLUDE REGEX "^TESSERA_MOCK=")
    endif()
    list(APPEND env "XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config")
    add_test(NAME seam.${name} COMMAND ${exe})
    set_tests_properties(seam.${name} PROPERTIES
        LABELS "seam;cpp"
        ENVIRONMENT "${env}"
        FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
        TIMEOUT 120)
endfunction()

function(tessera_seam_helper name)
    cmake_parse_arguments(ARG "" "" "SOURCES;LIBS" ${ARGN})
    add_executable(tessera_seam_${name} ${ARG_SOURCES})
    set_target_properties(tessera_seam_${name} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests")
    target_link_libraries(tessera_seam_${name} PRIVATE Qt6::Core Qt6::DBus ${ARG_LIBS})
endfunction()

include("${CMAKE_CURRENT_SOURCE_DIR}/seams.cmake")
