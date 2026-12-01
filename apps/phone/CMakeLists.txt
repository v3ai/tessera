# Phone. Real calls go through ModemManagerQt (Voice) when it is installed; otherwise the app builds
# with a backend that reports "no telephony" and still runs (mock mode needs neither).
find_package(KF6ModemManagerQt QUIET)
set(_phone_libs Qt6::DBus)
if(KF6ModemManagerQt_FOUND)
    list(APPEND _phone_libs KF6::ModemManagerQt)
endif()

# Local design tokens (a QML singleton) until the Kit has them, see docs/core-requests/kit-phone.md.
set_source_files_properties(qml/PhoneTokens.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

tessera_add_app(
    NAME phone
    TITLE "Phone"
    DESKTOP_ID org.tessera.Phone
    ICON assets/icon.svg
    CATEGORIES "Telephony;Utility;"
    COMMENT "Make calls, see recent calls and favorites"
    KEYWORDS phone call dial keypad recents voicemail contacts
    LIBS ${_phone_libs}
)
if(KF6ModemManagerQt_FOUND)
    target_compile_definitions(tessera_app_phone PRIVATE PHONE_HAVE_MM=1)
endif()
