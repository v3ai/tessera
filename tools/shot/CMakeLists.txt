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
    # Swipe up from the bottom edge in an app must go home (asserted, not just rendered).
    add_test(NAME shot.script COMMAND tessera-shot --backend software --strict --windows notes --after-ms 100
             --script "[{\"expect\":{\"appVisible\":true,\"foregroundAppId\":\"org.tessera.mock.notes\"}},{\"drag\":{\"from\":[196,845],\"to\":[196,500],\"ms\":200}},{\"wait\":100},{\"expect\":{\"appVisible\":false,\"foregroundAppId\":\"\"}},{\"expectWindows\":1}]"
             --out "${CMAKE_BINARY_DIR}/test-shots/script.png")
    set_tests_properties(shot.shell shot.component shot.script PROPERTIES
        LABELS "shot" ENVIRONMENT "${TESSERA_TEST_ENV}" TIMEOUT 60)
    # The scripted 200 ms flick must arrive in real time to read as a flick
    # home; under emulation (package check, -LE timing) it reads as a pause.
    set_tests_properties(shot.script PROPERTIES LABELS "shot;timing")

    # The GL path the phone uses (Material blur/masks, ShaderEffectSource):
    # private Xvfb + GLX/llvmpipe. Only registered when Xvfb is installed.
    find_program(XVFB_EXE Xvfb)
    if(XVFB_EXE)
        add_test(NAME shot.shell_gl COMMAND tessera-shot --backend xvfb --strict
                 --out "${CMAKE_BINARY_DIR}/test-shots/shell-gl.png")
        add_test(NAME shot.cc_gl COMMAND tessera-shot --backend xvfb --strict --state "{\"ccOpen\":true}"
                 --out "${CMAKE_BINARY_DIR}/test-shots/cc-gl.png")
        # Glass on the GL path: the dock samples the shared wallpaper blur, nothing on the lock
        # screen captures the underlay (so an unlock swipe re-blurs nothing), the home wallpaper
        # is not drawn under the resting lock screen and comes back for Control Center, the
        # search veil captures once. Each check warns, and --strict fails on a warning.
        add_test(NAME shot.glass_gl COMMAND tessera-shot --backend xvfb --strict
                 --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/glass_gl.json"
                 --out "${CMAKE_BINARY_DIR}/test-shots/glass-gl.png")
        set(_gl_env "${TESSERA_TEST_ENV}")
        list(FILTER _gl_env EXCLUDE REGEX "^QT_QPA_PLATFORM=")
        set_tests_properties(shot.shell_gl shot.cc_gl shot.glass_gl PROPERTIES
            LABELS "shot;gl" ENVIRONMENT "${_gl_env}" TIMEOUT 90)
    endif()
endif()

install(TARGETS tessera-shot RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
