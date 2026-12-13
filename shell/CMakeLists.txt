# Tessera.Shell + the `tessera` executable. OWNED BY CORE.
# libwayland-server directly: protocol version and frame fixes on Qt's globals
# (src/protocolversions.*).
find_package(PkgConfig REQUIRED)
pkg_check_modules(WAYLAND_SERVER REQUIRED IMPORTED_TARGET wayland-server)
# libwayland-client: one private connection to our own display at start
# (src/textinputprimer.*).
pkg_check_modules(WAYLAND_CLIENT_SHELL REQUIRED IMPORTED_TARGET wayland-client)
tessera_module(shell
    URI Tessera.Shell
    DEPENDS Tessera.Core Tessera.Wallpaper Tessera.HomeScreen Tessera.AppSwitcher Tessera.Search
            Tessera.LockScreen Tessera.Notifications Tessera.StatusBar Tessera.ControlCenter
            Tessera.Osd Tessera.Power Tessera.Setup Tessera.Keyboard Tessera.Services Tessera.Voice
            QtWayland.Compositor QtWayland.Compositor.XdgShell
    LIBS Qt6::DBus Qt6::WaylandCompositor PkgConfig::WAYLAND_SERVER PkgConfig::WAYLAND_CLIENT_SHELL
    QT DBus WaylandCompositor
)

add_executable(tessera main.cpp)
target_compile_definitions(tessera PRIVATE
    TESSERA_INSTALL_QML_DIR="${CMAKE_INSTALL_PREFIX}/${TESSERA_INSTALL_QMLDIR}")
target_link_libraries(tessera PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml Qt6::DBus Qt6::WaylandCompositor tessera_core tessera_shell)
# All QML modules must be built before the binary is usable.
add_dependencies(tessera tessera_shell)
install(TARGETS tessera RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

# Interaction and launch boost helper (root, socket-activated by tessera-boost.socket from the
# tessera-phone package; docs/DEVICE-TUNING.md). The distribution's compiler flags apply, plus PIE,
# stack protector, fortify and full relro like tessera-chauthtok.
enable_language(C)
add_executable(tessera-boostd boostd/tessera-boostd.c)
set_target_properties(tessera-boostd PROPERTIES
    C_STANDARD 11 C_STANDARD_REQUIRED ON C_EXTENSIONS ON
    AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
    POSITION_INDEPENDENT_CODE ON
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
target_compile_options(tessera-boostd PRIVATE -fstack-protector-strong
    "$<$<NOT:$<CONFIG:Debug>>:-U_FORTIFY_SOURCE;-D_FORTIFY_SOURCE=3>")
target_link_options(tessera-boostd PRIVATE LINKER:-z,relro LINKER:-z,now)
install(TARGETS tessera-boostd RUNTIME DESTINATION "${CMAKE_INSTALL_LIBEXECDIR}/tessera")
install(PROGRAMS session/tessera-session DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES session/tessera.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/wayland-sessions)
# The session at boot: a system unit, enabled by the tessera-phone package.
install(FILES session/vera-session.service DESTINATION ${CMAKE_INSTALL_PREFIX}/lib/systemd/system)
# Session integration: systemd --user target, X11 support, portals.
install(FILES session/tessera-session.target session/tessera-xwayland.service
        DESTINATION ${CMAKE_INSTALL_PREFIX}/lib/systemd/user)
install(PROGRAMS session/tessera-xwayland DESTINATION ${CMAKE_INSTALL_LIBEXECDIR}/tessera)
install(FILES session/tessera-portals.conf DESTINATION ${CMAKE_INSTALL_DATADIR}/xdg-desktop-portal)
install(FILES session/tessera-x11.conf DESTINATION ${CMAKE_INSTALL_PREFIX}/lib/tmpfiles.d)

if(TESSERA_BUILD_TESTS)
    # tessera-session must pick eglfs even if a login profile exports
    # QT_QPA_PLATFORM=wayland.
    add_test(NAME shell.session_qpa
             COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/tests/session_qpa_test.sh"
                     "${CMAKE_CURRENT_SOURCE_DIR}/session/tessera-session")
    # Boot time: the first frame does not wait for the deferred slots, and both stay within
    # generous budgets (tests/startup_budget.sh, shell/src/startuptrace.*).
    add_test(NAME shell.startup_budget
             COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/tests/startup_budget.sh" "$<TARGET_FILE:tessera>")
    set(_startup_env "${TESSERA_TEST_ENV}")
    list(FILTER _startup_env EXCLUDE REGEX "^QT_QPA_PLATFORM=")
    set_tests_properties(shell.startup_budget PROPERTIES
        LABELS "shell;compositor;timing"
        ENVIRONMENT "${_startup_env}"
        FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}|QObject::connect[(:]"
        TIMEOUT 90)
    # tessera-session / tessera-xwayland with fake tessera, systemctl and satellite.
    add_test(NAME shell.session_env
             COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/session/tests/session_env_test.sh"
                     "${CMAKE_CURRENT_SOURCE_DIR}/session")
    set_tests_properties(shell.session_env PROPERTIES LABELS shell TIMEOUT 120)
    # The compositor path: tessera (offscreen QPA) launches a real Wayland client
    # and must map it as an app window. run-nested.sh exits non-zero if tessera
    # fails, the client never maps, the screenshot is missing or the configured
    # size is wrong; any QML warning from Compositor.qml/Main.qml fails it too.
    # The test env minus QT_QPA_PLATFORM (the script picks the platform itself).
    set(_nested_env "${TESSERA_TEST_ENV}")
    list(FILTER _nested_env EXCLUDE REGEX "^QT_QPA_PLATFORM=")
    # 1x: the app area is 393x807 points = surface units.
    # Also the launch trace (core AppWindowModel): process start -> first buffer on screen.
    add_test(NAME shell.nested_client
             COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                     --expect-size 393x807
                     --expect-log "window [0-9]+ of pid [0-9]+: toplevel after [0-9]+ ms, first frame after [0-9]+ ms"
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
    # Boot the shell 24 times, 12 at once: the deferred slots' asynchronous creation crashed
    # about 1 run in 7 under load (see src/incubationcontroller.h). Skipped under emulation.
    add_test(NAME shell.stress_boot
             COMMAND "${CMAKE_SOURCE_DIR}/shell/tests/stress-boot.sh" -n 24 -j 12)
    set_tests_properties(shell.stress_boot PROPERTIES
        LABELS "shell;compositor;stress"
        ENVIRONMENT "${_nested_env};BUILD=${CMAKE_BINARY_DIR};DELAY=3500"
        SKIP_RETURN_CODE 77
        TIMEOUT 300)
endif()

if(TESSERA_BUILD_TESTS)
    # Render-late latency bench (tests/renderlate_bench.cpp, scripts/renderlate-bench.sh). Not a ctest.
    add_executable(tessera-renderlate-bench tests/renderlate_bench.cpp)
    target_link_libraries(tessera-renderlate-bench PRIVATE Qt6::Gui Qt6::Quick Qt6::Qml tessera_shell)
    set_target_properties(tessera-renderlate-bench PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
endif()

if(TESSERA_BUILD_TESTS)
    # Several 6 s settle + 2 s count rounds (tests/tst_idleframes.cpp).
    set_tests_properties(shell.tst_idleframes PROPERTIES TIMEOUT 240)

    # The whole shell at synthetic device profiles (tests/profiles/*.json): no QML warnings, nothing
    # laid out off-screen. "minimal" runs the small screen at the minimal tier (no blur, reduced motion).
    foreach(_p hd-720x1440 fwvga-480x854 sd-540x960 punchhole-left-720x1600 tall-1080x2340 fwvga-480x854:minimal)
        string(REPLACE ":" ";" _parts "${_p}")
        list(GET _parts 0 _profile)
        set(_name "${_profile}")
        set(_env "${TESSERA_TEST_ENV}" "TESSERA_DEVICE=${CMAKE_CURRENT_SOURCE_DIR}/tests/profiles/${_profile}.json")
        list(LENGTH _parts _n)
        if(_n GREATER 1)
            list(GET _parts 1 _tier)
            set(_name "${_profile}-${_tier}")
            list(APPEND _env "TESSERA_FAKE_CAPS=tier=${_tier}")
        endif()
        add_test(NAME shell.profile_${_name}
                 COMMAND tessera-qmltest -input "${CMAKE_CURRENT_SOURCE_DIR}/tests/profiles/tst_profilesmoke.qml"
                         -import "${TESSERA_QML_DIR}")
        set_tests_properties(shell.profile_${_name} PROPERTIES
            LABELS "shell;qml;profiles"
            ENVIRONMENT "${_env}"
            FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
            TIMEOUT 300)
    endforeach()

    # tessera-shellclient (tests/shellclient.c): a raw-protocol client that binds
    # wl_seat v5 and wl_data_device_manager v3 and reports focus, clipboard, frame
    # callbacks and close handling. Built when wayland-scanner, libwayland-client
    # and xdg-shell.xml are available (like tools/testclient's idle client).
    find_program(TESSERA_WAYLAND_SCANNER wayland-scanner)
    set(_xdg_xml "")
    foreach(_d /usr/share/wayland-protocols /usr/local/share/wayland-protocols)
        if(EXISTS "${_d}/stable/xdg-shell/xdg-shell.xml")
            set(_xdg_xml "${_d}/stable/xdg-shell/xdg-shell.xml")
        endif()
    endforeach()
    if(TESSERA_WAYLAND_SCANNER AND _xdg_xml)
        pkg_check_modules(TESSERA_WAYLAND_CLIENT QUIET IMPORTED_TARGET wayland-client)
    endif()
    if(TESSERA_WAYLAND_CLIENT_FOUND)
        enable_language(C)
        set(_gen "${CMAKE_CURRENT_BINARY_DIR}/shellclient")
        file(MAKE_DIRECTORY "${_gen}")
        add_custom_command(OUTPUT "${_gen}/xdg-shell-client-protocol.h" "${_gen}/xdg-shell-protocol.c"
            COMMAND "${TESSERA_WAYLAND_SCANNER}" client-header "${_xdg_xml}" "${_gen}/xdg-shell-client-protocol.h"
            COMMAND "${TESSERA_WAYLAND_SCANNER}" private-code "${_xdg_xml}" "${_gen}/xdg-shell-protocol.c"
            DEPENDS "${_xdg_xml}")
        add_executable(tessera-shellclient tests/shellclient.c
                       "${_gen}/xdg-shell-protocol.c" "${_gen}/xdg-shell-client-protocol.h")
        target_include_directories(tessera-shellclient PRIVATE "${_gen}")
        target_link_libraries(tessera-shellclient PRIVATE PkgConfig::TESSERA_WAYLAND_CLIENT)
        set_target_properties(tessera-shellclient PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")

        set(_shellclient "$<TARGET_FILE:tessera-shellclient>")
        # W2 + W3: a newly mapped window gets the keyboard focus (wl_keyboard.enter),
        # and text copied in one client pastes in another (wl_seat v5,
        # wl_data_device_manager v3, selection handed over on focus change).
        add_test(NAME shell.nested_clipboard
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "${_shellclient} --pair tessera-clip-42"
                         --expect-log "copier: keyboard enter" --expect-log "copier: activated 1"
                         --expect-log "copier: selection owned"
                         --expect-log "copier: keyboard leave" --expect-log "paster: keyboard enter"
                         --expect-log "paster: pasted 'tessera-clip-42'"
                         --expect-log "tessera: advertising wl_seat v5"
                         --forbid-log "need interface version"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-clipboard.png")
        # W5 + W6: a window that is not on screen gets no frame callbacks and loses
        # the activated state; it comes back when the app is shown again.
        add_test(NAME shell.nested_hidden_frames
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "${_shellclient} --animate"
                         --expect-log "animator: frames [0-9]+"
                         --expect-log "window 1 frames paused \\(hidden\\)"
                         --expect-log "animator: activated 0"
                         --expect-log "animator: frames stalled"
                         --expect-log "window 1 frames resumed"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-hidden-frames.png")
        # Auto-lock off first (ephemeral settings): with TESSERA_TEST_TIMEOUT_SCALE the timeline
        # stretches past the 30 s idle lock, and a locked, blanked screen rightly keeps the
        # window paused when it is activated.
        set(_env_shell.nested_hidden_frames
            "TESSERA_EVAL=0:SettingsStore.setValue('display.autoLock', 0)|2500:ShellState.goHome()|4500:AppWindowModel.activate(1)")
        # A keep-alive client (the browser) hides its window and maps it again on the same
        # wl_surface: the re-mapped surface must get frame callbacks (it was paused while hidden
        # and the new window is not on screen yet; the screen is off here so it cannot be; issue #9).
        add_test(NAME shell.nested_remap
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "${_shellclient} --remap"
                         --expect-log "window 1 frames paused \\(hidden\\)"
                         --expect-log "remap: hidden"
                         --expect-log "remap: mapped 2"
                         --expect-log "remap: frame after remap"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-remap.png")
        set(_env_shell.nested_remap
            "TESSERA_EVAL=0:SettingsStore.setValue('display.autoLock', 0)|2500:ShellState.goHome()|3200:ShellState.screenOn=false")
        # Each global is advertised once (wp_viewporter was twice, issue #15) and xdg_wm_base
        # is v2 (xwayland-satellite refuses v1, issue #10).
        add_test(NAME shell.nested_globals
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "${_shellclient} --globals"
                         --expect-log "globals: wp_viewporter v1"
                         --expect-log "globals: xdg_wm_base v2"
                         --expect-log "tessera: advertising xdg_wm_base v2"
                         --forbid-log "globals: duplicate"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-globals.png")
        # W5: swiping an app away ends its process even if it closes its window and
        # stays running (and ignores SIGTERM).
        add_test(NAME shell.nested_reap
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen
                         --client "${_shellclient} --linger --ignore-term"
                         --expect-log "linger: window closed, still running"
                         --expect-log "has no window left, sending SIGTERM"
                         --expect-log "still alive, sending SIGKILL"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-reap.png")
        set(_env_shell.nested_reap "TESSERA_EVAL=0:SettingsStore.setValue('display.autoLock', 0)|2000:AppWindowModel.close(1)"
            "TESSERA_REAP_GRACE_MS=800")
        # Desktop apps fill the app area like Tessera apps, even when they ask for a
        # minimum size larger than the screen (FP4 points -> 360x740 surface units).
        add_test(NAME shell.nested_desktop_min_size
                 COMMAND "${CMAKE_SOURCE_DIR}/scripts/run-nested.sh" --mode offscreen --scale 2.75
                         --client "${_shellclient} --min-size 1024x768"
                         --expect-log "client: configure 360x740"
                         --forbid-log "client: configure 1024x768"
                         "${CMAKE_BINARY_DIR}/test-shots/nested-desktop-min-size.png")
        set(_shellclient_tests shell.nested_clipboard shell.nested_hidden_frames shell.nested_remap shell.nested_globals shell.nested_reap
                               shell.nested_desktop_min_size)
        foreach(_t IN LISTS _shellclient_tests)
            set_tests_properties(${_t} PROPERTIES
                LABELS "shell;compositor"
                ENVIRONMENT "${_nested_env};BUILD=${CMAKE_BINARY_DIR};DELAY=6500;${_env_${_t}}"
                FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}|screenshot failed|QObject::connect[(:]|eval failed"
                TIMEOUT 90)
        endforeach()
    endif()
endif()
