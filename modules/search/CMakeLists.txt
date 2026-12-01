# Tessera.Search — owned by the `search` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(search
    URI Tessera.Search
    DEPENDS Tessera.Core
)

# End-to-end: tapping the home Search pill raises the on-screen keyboard
# (overlays spec SR-1). Needs the virtual keyboard's platform input context
# plugin (Debian: qt6-virtualkeyboard-plugin); without it no keyboard can
# ever show, so the check is only registered where it can pass.
if(TESSERA_BUILD_TESTS)
    find_file(TESSERA_VKB_INPUTCONTEXT
        NAMES libqtvirtualkeyboardplugin.so
        PATHS "${QT6_INSTALL_PREFIX}/${QT6_INSTALL_PLUGINS}/platforminputcontexts"
              /usr/lib/x86_64-linux-gnu/qt6/plugins/platforminputcontexts
              /usr/lib/aarch64-linux-gnu/qt6/plugins/platforminputcontexts
              /usr/lib/qt6/plugins/platforminputcontexts
        NO_DEFAULT_PATH)
    if(TESSERA_VKB_INPUTCONTEXT)
        add_test(NAME search.e2e_keyboard
                 COMMAND tessera-shot --backend software --strict
                         --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/search-keyboard.json"
                         --out "${CMAKE_BINARY_DIR}/test-shots/search-keyboard.png")
        set_tests_properties(search.e2e_keyboard PROPERTIES
            LABELS "search;shot" ENVIRONMENT "${TESSERA_TEST_VKB_ENV}" TIMEOUT 90)
    else()
        message(STATUS "search: virtual keyboard input context plugin not found, "
                       "search.e2e_keyboard not registered")
    endif()
endif()
