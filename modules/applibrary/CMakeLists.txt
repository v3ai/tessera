# Tessera.AppLibrary — owned by the `applibrary` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(applibrary
    URI Tessera.AppLibrary
    DEPENDS Tessera.Core
    SINGLETONS AppCategories.qml
)

# The edge-gesture strokes are timed in wall-clock ms (the late zone needs 30 pt within 60 ms of
# the press): label "timing", like the app switcher's real-time gestures, so QEMU runs
# (`ctest -LE timing` in a package build's check) skip them. They run on hosts and on hardware.
if(TEST applibrary.tst_edgegesture)
    set_property(TEST applibrary.tst_edgegesture APPEND PROPERTY LABELS timing)
endif()
