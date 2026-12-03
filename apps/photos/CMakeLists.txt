tessera_add_app(
    NAME photos
    SUSPEND_IN_BACKGROUND
    TITLE "Photos"
    DESKTOP_ID org.tessera.Photos
    ICON assets/icon.svg
    CATEGORIES "Graphics;Viewer;"
    COMMENT "Browse, view and edit your photos"
    KEYWORDS photos pictures gallery images camera album
)

# No Qt types that redeclare Item members (Qt 6.12 warns at load; the desktop Qt does not).
if(TESSERA_BUILD_TESTS)
    add_test(NAME app.photos.qml_types
             COMMAND "${CMAKE_COMMAND}" -DDIR=${CMAKE_CURRENT_SOURCE_DIR}/qml
                     -P ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_qml_types.cmake)
    set_tests_properties(app.photos.qml_types PROPERTIES LABELS "app;app.photos")
endif()
