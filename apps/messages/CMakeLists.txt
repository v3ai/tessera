# The SMS backend talks to ModemManager over plain QtDBus (src/smsbackend.*): no ModemManagerQt.
# Mock mode (TESSERA_MOCK=1) uses a deterministic in-process backend.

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
    LIBS Qt6::DBus
)
