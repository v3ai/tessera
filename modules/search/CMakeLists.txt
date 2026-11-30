# Tessera.Search — owned by the `search` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(search
    URI Tessera.Search
    DEPENDS Tessera.Core
)
