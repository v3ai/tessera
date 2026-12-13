# Bash: a terminal launcher, not a Kit app (no QML). It ships
#   * tessera-app-bash: starts foot (app_id org.tessera.Bash) with foot.ini and a bash login shell
#   * org.tessera.Bash.desktop and the icon (+ -dark / -tinted variants), as tessera_add_app does
#   * xdg-override/applications/foot*.desktop: NoDisplay copies of foot's own launchers, installed to
#     share/tessera/xdg-override/applications, which tessera-session puts first in XDG_DATA_DIRS
# Build tree: build/bin/tessera-app-bash and build/share/applications/org.tessera.Bash.desktop
# (absolute Exec and Icon), so the dev shell and apps.discovery list it like every other app.
set(_src "${CMAKE_CURRENT_SOURCE_DIR}")
set(_id org.tessera.Bash)

# Launcher: reads ../share/tessera/bash/foot.ini relative to its bin/ (build tree and installed).
configure_file(tessera-app-bash "${CMAKE_BINARY_DIR}/bin/tessera-app-bash" COPYONLY)
configure_file(foot.ini "${CMAKE_BINARY_DIR}/share/tessera/bash/foot.ini" COPYONLY)

set(BASH_EXEC "${CMAKE_BINARY_DIR}/bin/tessera-app-bash")
set(BASH_ICON "${_src}/assets/icon.svg")
configure_file(${_id}.desktop.in "${CMAKE_BINARY_DIR}/share/applications/${_id}.desktop" @ONLY)
set(BASH_EXEC "tessera-app-bash")
set(BASH_ICON "${_id}")
configure_file(${_id}.desktop.in "${CMAKE_CURRENT_BINARY_DIR}/install/${_id}.desktop" @ONLY)

install(PROGRAMS tessera-app-bash DESTINATION "${CMAKE_INSTALL_BINDIR}")
install(FILES "${CMAKE_CURRENT_BINARY_DIR}/install/${_id}.desktop" DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
install(FILES foot.ini DESTINATION "${CMAKE_INSTALL_DATADIR}/tessera/bash")
install(FILES assets/icon.svg DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps" RENAME "${_id}.svg")
install(FILES assets/icon-dark.svg DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps" RENAME "${_id}-dark.svg")
install(FILES assets/icon-tinted.svg DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps" RENAME "${_id}-tinted.svg")
install(DIRECTORY xdg-override/ DESTINATION "${CMAKE_INSTALL_DATADIR}/tessera/xdg-override")

if(TESSERA_BUILD_TESTS)
    # The launcher with a fake foot: app_id, title, config, bash -l / sh -l, the [colors] copy for
    # foot < 1.26, no foot. Also `foot --check-config` on foot.ini when foot is installed.
    add_test(NAME app.bash.launcher
             COMMAND sh "${_src}/tests/launcher_test.sh" "${_src}/tessera-app-bash" "${_src}/foot.ini")
    set_tests_properties(app.bash.launcher PROPERTIES LABELS "app;app.bash" TIMEOUT 60)
    # The same under BusyBox ash, a shell with fewer features than bash or dash.
    find_program(TESSERA_BUSYBOX busybox)
    if(TESSERA_BUSYBOX)
        add_test(NAME app.bash.launcher_busybox
                 COMMAND sh "${_src}/tests/launcher_test.sh" "${_src}/tessera-app-bash" "${_src}/foot.ini"
                         "${TESSERA_BUSYBOX} sh")
        set_tests_properties(app.bash.launcher_busybox PROPERTIES LABELS "app;app.bash" TIMEOUT 60)
    endif()

    # The foot launchers are hidden by the overrides through XDG_DATA_DIRS precedence; Bash is listed.
    add_executable(tessera_app_bash_tst_entries tests/tst_entries.cpp)
    set_target_properties(tessera_app_bash_tst_entries PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests")
    target_link_libraries(tessera_app_bash_tst_entries PRIVATE Qt6::Test tessera_core)
    target_compile_definitions(tessera_app_bash_tst_entries PRIVATE
        BASH_SOURCE_DIR="${_src}"
        BASH_BUILD_DESKTOP="${CMAKE_BINARY_DIR}/share/applications/${_id}.desktop"
        BASH_INSTALL_DESKTOP="${CMAKE_CURRENT_BINARY_DIR}/install/${_id}.desktop")
    add_test(NAME app.bash.tst_entries COMMAND tessera_app_bash_tst_entries)
    set_tests_properties(app.bash.tst_entries PROPERTIES
        LABELS "app;app.bash;cpp"
        ENVIRONMENT "${TESSERA_TEST_ENV}"
        FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
        TIMEOUT 120)
endif()
