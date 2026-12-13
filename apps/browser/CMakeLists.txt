# Browser: QtWebEngine shell with a Kit UI.
#
# TESSERA_BROWSER_WEBENGINE = AUTO (default) | ON | OFF
#   AUTO  use Qt6 WebEngineQuick when found, otherwise build the placeholder engine
#   ON    require it (configure fails when missing)
#   OFF   never use it: the app shows a clear "web engine unavailable" page and the
#         built-in mock pages (this is what mock mode and the tests use anyway)
# Host packages: Debian/Ubuntu qt6-webengine-dev (+ qml6-module-qtwebengine); see docs/core-requests/kit-browser.md.
set(TESSERA_BROWSER_WEBENGINE "AUTO" CACHE STRING "Use QtWebEngine in the browser app: AUTO, ON or OFF")
set_property(CACHE TESSERA_BROWSER_WEBENGINE PROPERTY STRINGS AUTO ON OFF)

set(_browser_have_engine FALSE)
if(NOT TESSERA_BROWSER_WEBENGINE STREQUAL "OFF")
    find_package(Qt6 QUIET COMPONENTS WebEngineQuick)
    if(Qt6WebEngineQuick_FOUND)
        set(_browser_have_engine TRUE)
    elseif(TESSERA_BROWSER_WEBENGINE STREQUAL "ON")
        message(FATAL_ERROR "browser: TESSERA_BROWSER_WEBENGINE=ON but Qt6WebEngineQuick was not found")
    endif()
endif()

file(GLOB_RECURSE _browser_qml CONFIGURE_DEPENDS RELATIVE "${CMAKE_CURRENT_SOURCE_DIR}"
     "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.qml" "${CMAKE_CURRENT_SOURCE_DIR}/qml/*.js")
# DBus: single instance (a second launch with a URL forwards it to the running browser).
# Network: the control socket of the engine that stays alive (launcher/launcher.cpp).
# Test: synthetic touches for the trace scenario (the app runner links it anyway).
set(_browser_qt QT DBus Network Test)
set(_browser_libs LIBS Qt6::DBus Qt6::Network Qt6::Test)
if(_browser_have_engine)
    message(STATUS "browser: building with QtWebEngine")
    set(_browser_qt QT DBus Network Test WebEngineQuick)
    set(_browser_libs LIBS Qt6::DBus Qt6::Network Qt6::Test Qt6::WebEngineQuick)
else()
    message(STATUS "browser: QtWebEngine not found - building the placeholder engine (mock pages only)")
    list(FILTER _browser_qml EXCLUDE REGEX "qml/(WebPage|WebPane|WebProfiles)\\.qml$")
endif()

tessera_add_app(
    NAME browser
    TITLE "Browser"
    DESKTOP_ID org.tessera.Browser
    ICON assets/icon.svg
    CATEGORIES "Network;WebBrowser;"
    COMMENT "Browse the web"
    KEYWORDS browser web internet url bookmarks tabs
    # Never become the browser in the prewarmed app host: the desktop entry runs the launcher,
    # which hands over to the browser's own background engine (X-Tessera-Prewarm).
    NO_PREWARM
    QML ${_browser_qml}
    ${_browser_qt}
    ${_browser_libs}
)

if(_browser_have_engine)
    target_compile_definitions(tessera_app_browser PUBLIC BROWSER_HAS_WEBENGINE=1)
endif()

# Two executables. `tessera-app-browser` (what the desktop entry runs) is the launcher: plain
# libc, it asks a living engine to show its window and otherwise becomes the engine.
# `tessera-app-browser-engine` is the app itself (the target tessera_add_app made).
set_target_properties(tessera-app-browser PROPERTIES OUTPUT_NAME tessera-app-browser-engine)
# The generated main() uses nothing of the app library, so a linker that drops unused libraries
# (--as-needed: the default on Ubuntu) left it out and it was only loaded with the
# QML module, after QGuiApplication existed. Its static initialiser has to run before that:
# QtWebEngineQuick::initialize() and the Chromium switches belong before the application object.
target_link_options(tessera-app-browser PRIVATE "LINKER:--no-as-needed")
if(TARGET tessera_app_browser_tst_webengine)
    # The same for the test that runs the real engine.
    target_link_options(tessera_app_browser_tst_webengine PRIVATE "LINKER:--no-as-needed")
endif()
add_executable(tessera_browser_launcher launcher/launcher.cpp)
set_target_properties(tessera_browser_launcher PROPERTIES OUTPUT_NAME tessera-app-browser)
install(TARGETS tessera_browser_launcher RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
if(TARGET tessera_app_browser_tst_browsercore)
    # The launcher tests run the real program against a socket of their own.
    target_compile_definitions(tessera_app_browser_tst_browsercore PRIVATE
        BROWSER_LAUNCHER="$<TARGET_FILE:tessera_browser_launcher>")
    add_dependencies(tessera_app_browser_tst_browsercore tessera_browser_launcher)
endif()

# tessera_add_app does not know about URL handlers: make the generated .desktop files claim the
# web schemes and HTML files (the shell or xdg-open starts the handler with the URL in %u).
foreach(_desktop
        "${CMAKE_BINARY_DIR}/share/applications/org.tessera.Browser.desktop"
        "${CMAKE_CURRENT_BINARY_DIR}/org.tessera.Browser.desktop")
    if(EXISTS "${_desktop}")
        file(READ "${_desktop}" _content)
        if(NOT _content MATCHES "x-scheme-handler")
            string(REGEX REPLACE "Exec=([^\n]*)" "Exec=\\1 %u" _content "${_content}")
            string(APPEND _content "MimeType=x-scheme-handler/http;x-scheme-handler/https;text/html;application/xhtml+xml;\n")
            file(WRITE "${_desktop}" "${_content}")
        endif()
        # The shell starts `Exec --background` at idle after boot (AppModel.prewarmApps).
        if(NOT _content MATCHES "X-Tessera-Prewarm")
            file(APPEND "${_desktop}" "X-Tessera-Prewarm=true\n")
        endif()
    endif()
endforeach()
