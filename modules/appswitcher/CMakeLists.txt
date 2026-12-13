# Tessera.AppSwitcher — owned by the `appswitcher` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(appswitcher
    URI Tessera.AppSwitcher
    SINGLETONS SwitcherState.qml
    DEPENDS Tessera.Core
    QT ShaderTools
)

# Shaders live in shaders/ and are compiled to .qsb at build time.
qt_add_shaders(tessera_appswitcher "appswitcher_shaders"
    PREFIX "/qt/qml/Tessera/AppSwitcher"
    FILES
        shaders/roundedclip.frag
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
        "hard-stop|browser,notes"
        # Home bar travel (docs/specs/gestures-home-bar.md section 5).
        "lift-rollback|notes"
        "lift-gap|browser,notes"
        "short-flick|notes"
        "steady-swipe|browser,notes"
        "slow-short-drag|notes"
        "late-start|notes"
        "side-flick|browser,notes"
        "diagonal-quick|browser,notes"
        "graze-home|notes"
        "angled-home|browser,notes"
        # The sheet model (docs/specs/gestures-home-bar.md section 7).
        "diagonal-left-corner|browser,notes"
        "diagonal-right-corner|browser,notes"
        "curve-up|browser,notes"
        "curve-side|browser,notes")
    # Label "timing": the outcome depends on wall-clock time between the scripted events, so
    # only a host that delivers them in real time can run them (`ctest -LE timing` elsewhere,
    # e.g. under QEMU in a package build's check):
    #   release velocity decides the target:  flick-home, medium-flick, home-flick, arc-right,
    #                                         close-card, hard-stop (decay after a 70 ms stop)
    #   a short pause or tap window decides:  relaunch (60 ms), tap-stop (40 ms), quick-grab (30 ms)
    #   home bar travel: all of them (flick speeds, a 60 ms gap before the lift, a steady swipe)
    set(_realtime_gestures flick-home medium-flick home-flick arc-right close-card hard-stop
                           relaunch tap-stop quick-grab
                           lift-rollback lift-gap short-flick steady-swipe slow-short-drag late-start
                           side-flick diagonal-quick graze-home angled-home
                           diagonal-left-corner diagonal-right-corner curve-up curve-side)
    foreach(_g IN LISTS _gestures)
        string(REPLACE "|" ";" _parts "${_g}")
        list(GET _parts 0 _gname)
        list(GET _parts 1 _gwindows)
        add_test(NAME appswitcher.gesture_${_gname}
                 COMMAND tessera-shot --backend software --strict --windows ${_gwindows} --after-ms 100
                         --script "${CMAKE_CURRENT_SOURCE_DIR}/tests/gestures/${_gname}.json"
                         --out "${CMAKE_BINARY_DIR}/test-shots/gesture-${_gname}.png")
        set(_glabels "appswitcher;shot")
        if(_gname IN_LIST _realtime_gestures)
            list(APPEND _glabels timing)
        endif()
        set_tests_properties(appswitcher.gesture_${_gname} PROPERTIES
            LABELS "${_glabels}" ENVIRONMENT "${TESSERA_TEST_ENV}" TIMEOUT 90)
    endforeach()
endif()
