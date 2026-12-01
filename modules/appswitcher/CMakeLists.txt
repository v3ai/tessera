# Tessera.AppSwitcher — owned by the `appswitcher` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(appswitcher
    URI Tessera.AppSwitcher
    SINGLETONS SwitcherState.qml
    DEPENDS Tessera.Core
)

# Scripted end-to-end gestures with expect steps (tests/gestures/*.json), run
# through the whole shell by tessera-shot on the software renderer.
if(TESSERA_BUILD_TESTS)
    set(_gestures
        "flick-home|notes"
        "pause-switcher|browser,notes"
        "close-card|browser,notes"
        "tap-card|browser,notes"
        "quick-switch|browser,notes"
        "cancel-drag|browser,notes"
        "switcher-to-home|browser,notes"
        "quick-stack|phone,browser,notes"
        "pause-back|notes"
        "medium-flick|notes"
        "relaunch|notes"
        "quick-grab|phone,browser,notes"
        "tap-stop|browser,notes,phone,mail"
        "home-hold-switcher|browser,notes"
        "home-quick-switch|browser,notes"
        "home-flick|browser,notes"
        "arc-right|browser,notes"
        "hard-stop|browser,notes")
    foreach(_g IN LISTS _gestures)
        string(REPLACE "|" ";" _parts "${_g}")
        list(GET _parts 0 _gname)
        list(GET _parts 1 _gwindows)
        add_test(NAME appswitcher.gesture_${_gname}
                 COMMAND tessera-shot --backend software --strict --windows ${_gwindows} --after-ms 100
                         --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/gestures/${_gname}.json"
                         --out "${CMAKE_BINARY_DIR}/test-shots/gesture-${_gname}.png")
        set_tests_properties(appswitcher.gesture_${_gname} PROPERTIES
            LABELS "appswitcher;shot" ENVIRONMENT "${TESSERA_TEST_ENV}" TIMEOUT 90)
    endforeach()
endif()
