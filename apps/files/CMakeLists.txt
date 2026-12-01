tessera_add_app(
    NAME files
    TITLE "Files"
    DESKTOP_ID org.tessera.Files
    ICON assets/icon.svg
    CATEGORIES "Utility;FileManager;"
    COMMENT "Browse, preview and organise files"
    KEYWORDS files folders documents downloads storage browse
    # DBus: "Install Android App" (org.tessera.Android1 on the session bus).
    QT DBus
    LIBS Qt6::DBus
)

# PDF preview needs QtPdf; without it PDFs get an "open with another app" card.
find_package(Qt6 QUIET OPTIONAL_COMPONENTS Pdf)
if(TARGET Qt6::Pdf)
    target_link_libraries(tessera_app_files PUBLIC Qt6::Pdf)
    target_compile_definitions(tessera_app_files PUBLIC FILES_HAVE_PDF)
endif()
