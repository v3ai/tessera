# Tessera.Core — OWNED BY CORE. Swarm agents: do not edit; file docs/core-requests/<module>.md.
tessera_module(core
    URI Tessera.Core
    SINGLETONS Theme.qml Motion.qml Backdrops.qml Clock.qml
    DEPENDS QtQuick.Effects QtWayland.Compositor QtWayland.Compositor.XdgShell
    QT DBus Svg WaylandCompositor QuickControls2 ShaderTools
    LIBS Qt6::DBus Qt6::Svg Qt6::WaylandCompositor Qt6::QuickControls2
    PLUGIN_SOURCE plugin/coreplugin.cpp
    PLUGIN_CLASS TesseraCorePlugin
)
# Shaders live in shaders/ and are compiled to .qsb at build time.
qt_add_shaders(tessera_core "core_shaders"
    PREFIX "/qt/qml/Tessera/Core"
    FILES
        shaders/materialpatch.frag
)
target_include_directories(tessera_coreplugin PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}/src")
target_link_libraries(tessera_coreplugin PRIVATE tessera_core)
# Mock mode draws the first-party apps' own artwork (apps/<app>/assets/icon.svg) when the source tree
# is there ($TESSERA_SOURCE_DIR first); installed builds fall back to generated tiles.
target_compile_definitions(tessera_core PRIVATE TESSERA_SOURCE_ROOT="${CMAKE_SOURCE_DIR}")
# tst_singleinstance starts real Wayland clients against an in-process compositor.
if(TARGET tessera_core_tst_singleinstance)
    target_compile_definitions(tessera_core_tst_singleinstance PRIVATE
        TESSERA_TESTCLIENT="$<TARGET_FILE:tessera-testclient>")
    add_dependencies(tessera_core_tst_singleinstance tessera-testclient)
endif()
# tst_edgetoedge checks configure sizes and the top-edge colour of real clients.
if(TARGET tessera_core_tst_edgetoedge)
    target_compile_definitions(tessera_core_tst_edgetoedge PRIVATE
        TESSERA_TESTCLIENT="$<TARGET_FILE:tessera-testclient>")
    add_dependencies(tessera_core_tst_edgetoedge tessera-testclient)
endif()
# tst_surfacetouch taps a real client at a non-1 surface scale.
if(TARGET tessera_core_tst_surfacetouch)
    target_compile_definitions(tessera_core_tst_surfacetouch PRIVATE
        TESSERA_TESTCLIENT="$<TARGET_FILE:tessera-testclient>")
    add_dependencies(tessera_core_tst_surfacetouch tessera-testclient)
endif()
