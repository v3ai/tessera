# Local QML singletons (the app helper has no SINGLETONS argument; source properties are
# directory scoped, so setting them before tessera_add_app() is enough).
set_source_files_properties(qml/NotesTheme.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

tessera_add_app(
    NAME notes
    SUSPEND_IN_BACKGROUND
    TITLE "Notes"
    DESKTOP_ID org.tessera.Notes
    ICON assets/icon.svg
    CATEGORIES "Office;Utility;"
    COMMENT "Write notes, checklists and ideas"
    KEYWORDS notes memo checklist text write jot
)
