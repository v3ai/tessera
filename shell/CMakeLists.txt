# Tessera.Shell + the `tessera` executable. OWNED BY CORE.
tessera_module(shell
    URI Tessera.Shell
    DEPENDS Tessera.Core Tessera.Wallpaper Tessera.HomeScreen Tessera.AppSwitcher Tessera.Search
            Tessera.LockScreen Tessera.Notifications Tessera.StatusBar Tessera.ControlCenter
            Tessera.Osd Tessera.Power Tessera.Setup Tessera.Keyboard Tessera.Services
            QtWayland.Compositor QtWayland.Compositor.XdgShell
)

add_executable(tessera main.cpp)
target_compile_definitions(tessera PRIVATE
    TESSERA_INSTALL_QML_DIR="${CMAKE_INSTALL_PREFIX}/${TESSERA_INSTALL_QMLDIR}")
target_link_libraries(tessera PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml Qt6::WaylandCompositor tessera_core)
# All QML modules must be built before the binary is usable.
add_dependencies(tessera tessera_shell)
install(TARGETS tessera RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(PROGRAMS session/tessera-session DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES session/tessera.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/wayland-sessions)

if(TESSERA_BUILD_TESTS)
    # The compositor path: tessera (offscreen QPA) launches a real Wayland client
    # and must map it as an app window.
    add_test(NAME shell.nested_client
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                     "${CMAKE_BINARY_DIR}/test-shots/nested-offscreen.png")
    set_tests_properties(shell.nested_client PROPERTIES
        LABELS "shell;compositor"
        ENVIRONMENT "BUILD=${CMAKE_BINARY_DIR};DELAY=2000"
        PASS_REGULAR_EXPRESSION "window [0-9]+ added app_id=org.tessera.TestClient"
        TIMEOUT 60)
endif()
