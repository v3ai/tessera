# Tessera.Kit - UI toolkit for Tessera apps (original code, own tokens).
# Deliberately does NOT link tessera_core: apps are separate processes that must not
# pull the compositor in. Tokens are copied into KitTheme/KitMotion and a ctest keeps
# them in sync (tests/check-tokens.sh).

set(src "${CMAKE_CURRENT_SOURCE_DIR}")
file(GLOB kit_qml CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/qml/*.qml" "${src}/qml/*.js")
file(GLOB kit_cpp CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/src/*.cpp" "${src}/src/*.h")
list(SORT kit_qml)
list(SORT kit_cpp)

foreach(f IN LISTS kit_qml)
    get_filename_component(base "${f}" NAME)
    set_source_files_properties("${f}" PROPERTIES QT_RESOURCE_ALIAS "${base}")
    if(base STREQUAL "KitTheme.qml" OR base STREQUAL "KitMotion.qml")
        set_source_files_properties("${f}" PROPERTIES QT_QML_SINGLETON_TYPE TRUE)
    endif()
endforeach()

qt_add_library(tessera_kit SHARED)
qt_add_qml_module(tessera_kit
    URI Tessera.Kit
    VERSION 1.0
    OUTPUT_DIRECTORY "${TESSERA_QML_DIR}/Tessera/Kit"
    QML_FILES ${kit_qml}
    SOURCES ${kit_cpp}
    DEPENDENCIES QtQuick QtQuick.Shapes QtQuick.Effects QtQuick.Window
)
# Same AUTOGEN re-scan trick as cmake/Tessera.cmake: a changed C++ file list must re-run moc.
set(_srcstamp "${CMAKE_CURRENT_BINARY_DIR}/tessera_kit_sources.stamp")
set(_oldlist "")
if(EXISTS "${_srcstamp}")
    file(READ "${_srcstamp}" _oldlist)
endif()
if(NOT _oldlist STREQUAL "${kit_cpp}")
    file(REMOVE "${CMAKE_CURRENT_BINARY_DIR}/tessera_kit_autogen/timestamp")
    file(WRITE "${_srcstamp}" "${kit_cpp}")
endif()

target_include_directories(tessera_kit PUBLIC "$<BUILD_INTERFACE:${src}/src>")
# QuickControls2 only for QQuickAttachedPropertyPropagator (Elevation); no Controls style is loaded.
target_link_libraries(tessera_kit PUBLIC Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus
    PRIVATE tessera_appimage)  # AppImageApps: installing AppImages from Files and Browser
# The performance-tier defaults: the same file the shell uses (one table, KitDevice::tierDefault).
qt_add_resources(tessera_kit "kit_tiers"
    PREFIX "/tessera/kit"
    BASE "${CMAKE_SOURCE_DIR}/modules/core/assets"
    FILES "${CMAKE_SOURCE_DIR}/modules/core/assets/tiers.json")

install(TARGETS tessera_kit LIBRARY DESTINATION "${TESSERA_INSTALL_LIBDIR}")
install(TARGETS tessera_kitplugin LIBRARY DESTINATION "${TESSERA_INSTALL_QMLDIR}/Tessera/Kit")
install(DIRECTORY "${TESSERA_QML_DIR}/Tessera/Kit/" DESTINATION "${TESSERA_INSTALL_QMLDIR}/Tessera/Kit"
        FILES_MATCHING PATTERN "qmldir" PATTERN "*.qmltypes")

# App entry point: QGuiApplication + engine + the headless screenshot mode.
add_library(tessera_apprunner STATIC runner/apprunner.cpp)
target_include_directories(tessera_apprunner PUBLIC "${src}/runner")
target_link_libraries(tessera_apprunner PUBLIC Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick PRIVATE Qt6::Test)
# The Kit types the prewarmed host loads ahead of the app (every QML type but the singletons).
set(_kit_types "")
foreach(f IN LISTS kit_qml)
    get_filename_component(base "${f}" NAME_WE)
    if(f MATCHES "\\.qml$" AND NOT base STREQUAL "KitTheme" AND NOT base STREQUAL "KitMotion")
        string(APPEND _kit_types "${base}:")
    endif()
endforeach()
target_compile_definitions(tessera_apprunner PRIVATE
    TESSERA_APP_INSTALL_QML_REL="${TESSERA_INSTALL_QMLDIR}"
    TESSERA_KIT_TYPES="${_kit_types}")

# The prewarmed app host: one idle process that has already started Qt and the Kit and becomes
# the next Kit app the shell launches (runner/README.md).
add_executable(tessera-apphost runner/apphost_main.cpp)
set_target_properties(tessera-apphost PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
target_link_libraries(tessera-apphost PRIVATE tessera_apprunner tessera_kit)
add_dependencies(tessera-apphost tessera_kitplugin)
install(TARGETS tessera-apphost RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
add_dependencies(tessera_apprunner tessera_kit)

# Creation-cost benchmark of Kit components (apps/kit/perf/README.md); not installed.
add_executable(tessera-kit-bench perf/kitbench.cpp)
set_target_properties(tessera-kit-bench PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
target_link_libraries(tessera-kit-bench PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick Qt6::Test)
add_dependencies(tessera-kit-bench tessera_kit)

if(TESSERA_BUILD_TESTS)
    tessera_register_tests(kit tessera_kit)
    add_test(NAME kit.token_sync COMMAND "${src}/tests/check-tokens.sh" "${CMAKE_SOURCE_DIR}")
    set_tests_properties(kit.token_sync PROPERTIES LABELS "kit")
    add_test(NAME kit.no_literal_radius COMMAND "${src}/tests/check-literals.sh" "${CMAKE_SOURCE_DIR}")
    set_tests_properties(kit.no_literal_radius PROPERTIES LABELS "kit")
    add_test(NAME apps.imports COMMAND "${src}/tests/check-imports.sh" "${CMAKE_SOURCE_DIR}")
    set_tests_properties(apps.imports PROPERTIES LABELS "kit")

    # No QML type may redeclare a member of its base (property bool enabled on an Item shadows
    # Item.enabled: disabled controls kept taking taps on Qt 6.12). The tool loads every type of
    # a module; apps can run it on their own module too:
    #   add_test(NAME app.<name>.overrides COMMAND tessera-qml-overrides
    #            --import ${TESSERA_QML_DIR} TesseraApp.<Name>)
    add_executable(tessera-qml-overrides tests/qmloverrides.cpp)
    set_target_properties(tessera-qml-overrides PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/bin")
    target_link_libraries(tessera-qml-overrides PRIVATE Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick)
    add_dependencies(tessera-qml-overrides tessera_kit)
    add_test(NAME kit.no_member_overrides
             COMMAND tessera-qml-overrides --import "${TESSERA_QML_DIR}" Tessera.Kit)
    set_tests_properties(kit.no_member_overrides PROPERTIES LABELS "kit" ENVIRONMENT "${TESSERA_TEST_ENV}" TIMEOUT 120)
    # Every app module; findings their owners still have to fix are listed in the allow file and
    # reported as "known" (the test lists entries that can be dropped once fixed).
    add_test(NAME apps.no_member_overrides
             COMMAND tessera-qml-overrides --import "${TESSERA_QML_DIR}"
                     --allow "${src}/tests/member-overrides-allow.txt" --skip Main "TesseraApp.*")
    set_tests_properties(apps.no_member_overrides PROPERTIES LABELS "kit;apps" TIMEOUT 300
        ENVIRONMENT "${TESSERA_TEST_ENV};XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config")
    # Hermetic: never read the developer's real shell.conf (dark mode / reduce motion).
    get_directory_property(_kit_tests TESTS)
    foreach(t IN LISTS _kit_tests)
        if(t MATCHES "^kit\\.")
            set_property(TEST "${t}" APPEND PROPERTY ENVIRONMENT "XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config")
        endif()
    endforeach()
endif()
