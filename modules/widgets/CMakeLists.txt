# Tessera.Widgets — owned by the `widgets` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(widgets
    URI Tessera.Widgets
    DEPENDS Tessera.Core Tessera.Services QtQuick.Shapes
    QT Network DBus
    LIBS Qt6::Network Qt6::DBus
    SINGLETONS WidgetCatalog.qml WidgetStyle.qml
)
