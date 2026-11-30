# Browser: QtWebEngine shell with a Kit UI.
#
# TESSERA_BROWSER_WEBENGINE = AUTO (default) | ON | OFF
#   AUTO  use Qt6 WebEngineQuick when found, otherwise build the placeholder engine
#   ON    require it (configure fails when missing)
#   OFF   never use it: the app shows a clear "web engine unavailable" page and the
#         built-in mock pages (this is what mock mode and the tests use anyway)
# Host packages: Debian/Ubuntu qt6-webengine-dev (+ qml6-module-qtwebengine),
# postmarketOS qt6-qtwebengine-dev; see docs/core-requests/kit-browser.md.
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
set(_browser_qt "")
set(_browser_libs "")
if(_browser_have_engine)
    message(STATUS "browser: building with QtWebEngine")
    set(_browser_qt QT WebEngineQuick)
    set(_browser_libs LIBS Qt6::WebEngineQuick)
else()
    message(STATUS "browser: QtWebEngine not found - building the placeholder engine (mock pages only)")
    list(FILTER _browser_qml EXCLUDE REGEX "qml/(WebPane|WebProfiles)\\.qml$")
endif()

tessera_add_app(
    NAME browser
    TITLE "Browser"
    DESKTOP_ID org.tessera.Browser
    ICON assets/icon.svg
    CATEGORIES "Network;WebBrowser;"
    COMMENT "Browse the web"
    KEYWORDS browser web internet url bookmarks tabs
    QML ${_browser_qml}
    ${_browser_qt}
    ${_browser_libs}
)

if(_browser_have_engine)
    target_compile_definitions(tessera_app_browser PUBLIC BROWSER_HAS_WEBENGINE=1)
endif()
