# tessera-shot — headless screenshot tool. OWNED BY CORE.
add_executable(tessera-shot main.cpp)
qt_add_resources(tessera-shot shothost PREFIX /tessera-shot FILES ShotHost.qml)
target_compile_definitions(tessera-shot PRIVATE TESSERA_BUILD_QML_DIR="${TESSERA_QML_DIR}"
    TESSERA_INSTALL_QML_DIR="${CMAKE_INSTALL_PREFIX}/${TESSERA_INSTALL_QMLDIR}")
target_link_libraries(tessera-shot PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml Qt6::Test tessera_core)
add_dependencies(tessera-shot tessera_shell)

if(TESSERA_BUILD_TESTS)
    # Smoke test: the whole shell renders headless with the software renderer.
    add_test(NAME shot.shell COMMAND tessera-shot --backend software --strict
             --out "${CMAKE_BINARY_DIR}/test-shots/shell.png")
    add_test(NAME shot.component COMMAND tessera-shot --backend software --strict
             --component Tessera.ControlCenter/ControlCenter --state "{\"ccOpen\":true}"
             --out "${CMAKE_BINARY_DIR}/test-shots/controlcenter.png")
    add_test(NAME shot.script COMMAND tessera-shot --backend software --strict --windows notes --after-ms 100
             --script "[{\"drag\":{\"from\":[196,845],\"to\":[196,500],\"ms\":200}},{\"wait\":100}]"
             --out "${CMAKE_BINARY_DIR}/test-shots/script.png")
    set_tests_properties(shot.shell shot.component shot.script PROPERTIES
        LABELS "shot" ENVIRONMENT "${TESSERA_TEST_ENV}" TIMEOUT 60)
endif()

install(TARGETS tessera-shot RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
