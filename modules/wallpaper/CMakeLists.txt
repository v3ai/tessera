# Tessera.Wallpaper — owned by the `wallpaper` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(wallpaper
    URI Tessera.Wallpaper
    DEPENDS Tessera.Core
)
