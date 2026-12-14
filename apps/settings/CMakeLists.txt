# Settings: Wi-Fi, Bluetooth, mobile, notifications, display, passcode, about ... (README.md).
# Wi-Fi uses NetworkManagerQt when it is installed; Bluetooth, ModemManager, logind and the
# shell's files are reached over plain D-Bus / files, so nothing else is required at build time.
find_package(KF6NetworkManagerQt QUIET)
set(_settings_libs Qt6::DBus Qt6::Network tessera_appimage)  # Downloaded Apps (tools/appimage)
if(KF6NetworkManagerQt_FOUND)
    list(APPEND _settings_libs KF6::NetworkManagerQt)
endif()

tessera_add_app(
    NAME settings
    SUSPEND_IN_BACKGROUND
    TITLE "Settings"
    DESKTOP_ID org.tessera.Settings
    ICON assets/icon.svg
    CATEGORIES "Settings;System;"
    COMMENT "Wireless, display, sounds, passcode and more"
    KEYWORDS settings preferences wifi bluetooth display brightness wallpaper passcode battery
    QT DBus Network
    LIBS ${_settings_libs}
)

# The release the About page shows: project(tessera VERSION) in the root CMakeLists.txt.
target_compile_definitions(tessera_app_settings PUBLIC TESSERA_VERSION="${PROJECT_VERSION}")

if(KF6NetworkManagerQt_FOUND)
    target_compile_definitions(tessera_app_settings PUBLIC SETTINGS_HAVE_NETWORKMANAGERQT)
endif()

# tessera_add_app does not know about URL handlers: make the generated .desktop files claim the
# tessera-settings:// scheme and LPA: links (eSIM activation codes); the shell starts the handler with the
# URL in %u.
foreach(_desktop
        "${CMAKE_BINARY_DIR}/share/applications/org.tessera.Settings.desktop"
        "${CMAKE_CURRENT_BINARY_DIR}/org.tessera.Settings.desktop")
    if(EXISTS "${_desktop}")
        file(READ "${_desktop}" _content)
        if(NOT _content MATCHES "x-scheme-handler")
            string(REGEX REPLACE "Exec=([^\n]*)" "Exec=\\1 %u" _content "${_content}")
            string(APPEND _content "MimeType=x-scheme-handler/tessera-settings;x-scheme-handler/lpa;\n")
            file(WRITE "${_desktop}" "${_content}")
        endif()
    endif()
endforeach()
