# Tessera.Core — OWNED BY CORE. Swarm agents: do not edit; file docs/core-requests/<module>.md.
tessera_module(core
    URI Tessera.Core
    SINGLETONS Theme.qml Motion.qml Backdrops.qml Clock.qml
    DEPENDS QtQuick.Effects QtWayland.Compositor QtWayland.Compositor.XdgShell
    QT DBus Svg WaylandCompositor QuickControls2
    LIBS Qt6::DBus Qt6::Svg Qt6::WaylandCompositor Qt6::QuickControls2
    PLUGIN_SOURCE plugin/coreplugin.cpp
    PLUGIN_CLASS TesseraCorePlugin
)
target_include_directories(tessera_coreplugin PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(tessera_coreplugin PRIVATE tessera_core)
