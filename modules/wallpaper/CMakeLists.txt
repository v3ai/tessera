# Tessera.Wallpaper - owned by the `wallpaper` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
# Shaders live in shaders/ and are compiled to .qsb at build time.
tessera_module(wallpaper
    URI Tessera.Wallpaper
    DEPENDS Tessera.Core
    QT Sensors ShaderTools
    LIBS Qt6::Sensors
)

qt_add_shaders(tessera_wallpaper "wallpaper_shaders"
    PREFIX "/qt/qml/Tessera/Wallpaper"
    FILES
        shaders/mesh.frag
        shaders/waves.frag
        shaders/orbs.frag
)
