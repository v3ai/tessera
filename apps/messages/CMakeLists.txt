# ModemManagerQt is optional at build time: without it the app still builds and shows
# "no SMS service" on the device (mock mode always works).
find_package(KF6ModemManagerQt QUIET)

set(_msg_libs Qt6::DBus)
if(KF6ModemManagerQt_FOUND)
    list(APPEND _msg_libs KF6::ModemManagerQt)
endif()

tessera_add_app(
    NAME messages
    TITLE "Messages"
    DESKTOP_ID org.tessera.Messages
    ICON assets/icon.svg
    CATEGORIES "Network;Chat;"
    COMMENT "Send and receive text messages"
    KEYWORDS messages sms text chat conversation
    QT DBus
    LIBS ${_msg_libs}
)

if(KF6ModemManagerQt_FOUND)
    target_compile_definitions(tessera_app_messages PUBLIC TESSERA_HAVE_MODEMMANAGER=1)
endif()
