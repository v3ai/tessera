# ModemManagerQt is optional at build time: without it the app still builds, but a real device
# then has no SMS backend at all (the thread view shows "Text messaging is unavailable"; mock mode
# always works). Packages for a phone must provide modemmanager-qt-dev: see
# docs/core-requests/kit-messages.md (request 9).
find_package(KF6ModemManagerQt QUIET)
if(NOT KF6ModemManagerQt_FOUND)
    message(WARNING "messages: KF6ModemManagerQt not found - this build cannot send or receive SMS on a device")
endif()

set(_msg_libs Qt6::DBus)
if(KF6ModemManagerQt_FOUND)
    list(APPEND _msg_libs KF6::ModemManagerQt)
endif()

# Local tokens the Kit lacks (see qml/MessagesTokens.qml).
set_source_files_properties(qml/MessagesTokens.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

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
