# Tessera.Shell + the `tessera` executable. OWNED BY CORE.
tessera_module(shell
    URI Tessera.Shell
    DEPENDS Tessera.Core Tessera.Wallpaper Tessera.HomeScreen Tessera.AppSwitcher Tessera.Search
            Tessera.LockScreen Tessera.Notifications Tessera.StatusBar Tessera.ControlCenter
            Tessera.Osd Tessera.Power Tessera.Setup Tessera.Keyboard Tessera.Services
            QtWayland.Compositor QtWayland.Compositor.XdgShell
    LIBS Qt6::DBus
    QT DBus
)

add_executable(tessera main.cpp)
target_compile_definitions(tessera PRIVATE
    TESSERA_INSTALL_QML_DIR="${CMAKE_INSTALL_PREFIX}/${TESSERA_INSTALL_QMLDIR}")
target_link_libraries(tessera PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml Qt6::DBus Qt6::WaylandCompositor tessera_core)
# All QML modules must be built before the binary is usable.
add_dependencies(tessera tessera_shell)
install(TARGETS tessera RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(PROGRAMS session/tessera-session DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES session/tessera.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/wayland-sessions)

if(TESSERA_BUILD_TESTS)
    # tessera-session must pick eglfs even if the login profile exports
    # QT_QPA_PLATFORM=wayland (postmarketos-base-ui-qt-wayland).
    add_test(NAME shell.session_qpa
             COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/tests/session_qpa_test.sh"
                     "${CMAKE_CURRENT_SOURCE_DIR}/session/tessera-session")
    # The compositor path: tessera (offscreen QPA) launches a real Wayland client
    # and must map it as an app window. run-nested.sh exits non-zero if tessera
    # fails, the client never maps, the screenshot is missing or the configured
    # size is wrong; any QML warning from Compositor.qml/Main.qml fails it too.
    # The test env minus QT_QPA_PLATFORM (the script picks the platform itself).
    set(_nested_env "${TESSERA_TEST_ENV}")
    list(FILTER _nested_env EXCLUDE REGEX "^QT_QPA_PLATFORM=")
    # 1x: the app area is 393x807 points = surface units.
    add_test(NAME shell.nested_client
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                     --expect-size 393x807
                     "${CMAKE_BINARY_DIR}/test-shots/nested-offscreen.png")
    # FP4 density: QT_SCALE_FACTOR 2.75, clients render 3x buffers, so the
    # configure size is 393x807 pt * 2.75 / 3 = 360x740 surface units.
    add_test(NAME shell.nested_client_hidpi
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                     --scale 2.75 --expect-size 360x740
                     "${CMAKE_BINARY_DIR}/test-shots/nested-offscreen-2.75.png")
    # A client that asks to be maximized keeps the app-area size (not the whole
    # output); one that asks for fullscreen gets the whole screen.
    add_test(NAME shell.nested_maximized
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen --scale 2.75
                     --client "$<TARGET_FILE:tessera-testclient> --maximized" --expect-size 360x740
                     "${CMAKE_BINARY_DIR}/test-shots/nested-maximized.png")
    add_test(NAME shell.nested_fullscreen
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen --scale 2.75
                     --client "$<TARGET_FILE:tessera-testclient> --fullscreen" --expect-size 360x780
                     "${CMAKE_BINARY_DIR}/test-shots/nested-fullscreen.png")
    # A transient dialog is drawn over its app and takes focus; closing it
    # returns focus to the app window (not the home screen).
    add_test(NAME shell.nested_dialog
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                     --client "$<TARGET_FILE:tessera-testclient> --dialog"
                     --expect-log "focus window 2 \\(app window 1\\)" --expect-log "dialog closed"
                     --forbid-log "app window 2\\)"
                     --expect-final-focus "focus window 1 \\(app window 1\\)"
                     "${CMAKE_BINARY_DIR}/test-shots/nested-dialog.png")
    # A client holding a zwp_idle_inhibitor_v1 (video player) must reach the
    # window model as an idle inhibitor (and so PowerController).
    get_property(_have_inhibit GLOBAL PROPERTY TESSERA_HAVE_IDLECLIENT)
    if(_have_inhibit)
        add_test(NAME shell.nested_idle_inhibit
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "$<TARGET_FILE:tessera-idleclient>"
                         --expect-log "tessera: idle inhibitors 1"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-idle-inhibit.png")
        set(_inhibit_test shell.nested_idle_inhibit)
    endif()
    set_tests_properties(shell.nested_client shell.nested_client_hidpi shell.nested_maximized
                         shell.nested_fullscreen shell.nested_dialog ${_inhibit_test} PROPERTIES
        LABELS "shell;compositor"
        ENVIRONMENT "${_nested_env};BUILD=${CMAKE_BINARY_DIR};DELAY=2000"
        # Qt logs a refused connect() as a category message, not as QWARN.
        FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}|screenshot failed|QObject::connect[(:]"
        TIMEOUT 60)
endif()

if(TESSERA_BUILD_TESTS)
    # Several 6 s settle + 2 s count rounds (tests/tst_idleframes.cpp).
    set_tests_properties(shell.tst_idleframes PROPERTIES TIMEOUT 240)
endif()
