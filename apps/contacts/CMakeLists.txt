# Local tokens the Kit lacks (see qml/ContactsTokens.qml).
set_source_files_properties(qml/ContactsTokens.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

tessera_add_app(
    NAME contacts
    SUSPEND_IN_BACKGROUND
    TITLE "Contacts"
    DESKTOP_ID org.tessera.Contacts
    ICON assets/icon.svg
    CATEGORIES "ContactManagement;Office;"
    COMMENT "Contacts"
    KEYWORDS contacts
    DEV
)
