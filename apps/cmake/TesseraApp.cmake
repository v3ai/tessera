# tessera_add_app() - one call per app, from apps/<name>/CMakeLists.txt.
#
#   tessera_add_app(
#       NAME notes                         # lowercase [a-z0-9-], also the directory name
#       TITLE "Notes"                      # launcher label
#       DESKTOP_ID org.tessera.Notes       # .desktop file name == Wayland app_id
#       ICON assets/icon.svg               # original SVG you drew (installed as the app icon)
#       [ICON_DARK assets/icon-dark.svg]   # dark / tinted appearance variants (default: the
#       [ICON_TINTED assets/icon-tinted.svg] # ICON path with -dark / -tinted, when that file exists)
#       [QML qml/Main.qml qml/Foo.qml ...] # default: every *.qml/*.js below qml/ (flat or nested)
#       [SOURCES src/store.cpp src/store.h]# optional C++ (QML_ELEMENT types), compiled into the app library
#       [LIBS Qt6::Sql] [QT Sql]           # extra link libraries / Qt components
#       [CATEGORIES "Office;Utility;"]     # freedesktop categories (default "Utility;")
#       [COMMENT "Jot things down"] [KEYWORDS memo text note]
#       [MIME_TYPES x-scheme-handler/tel image/png ...]  # handled types/URL schemes: MimeType= in the
#                                          # .desktop files and a %u (one URI/file) Exec argument
#       [MULTIPLE_URIS]                    # with MIME_TYPES: %U instead of %u (several files at once)
#       [SHOT_SCRIPT "[...]"]              # JSON steps for the ctest smoke screenshot
#       [NO_PREWARM]                       # never start this app from the prewarmed host (an app
#                                          # that must run code before QGuiApplication exists;
#                                          # automatic for apps that use Qt WebEngine)
#       [SUSPEND_IN_BACKGROUND]            # the shell may stop the app while it is out of sight and
#                                          # continue it when shown again (X-Tessera-Suspend=true).
#                                          # Only for apps with no background work: no playback,
#                                          # timers, alerts, transfers or D-Bus service others call.
#       [NODISPLAY]                        # hide from the launcher (template, helpers)
#       [DEV]                              # developer-only: installed only with -DTESSERA_INSTALL_DEV_APPS=ON
#   )
#
# Produces
#   * QML module  TesseraApp.<Name>   (lib tessera_app_<name>, import it in tests)
#   * executable  tessera-app-<name>   (build/bin), loads <module>/Main
#   * build/share/applications/<DESKTOP_ID>.desktop   (Exec = build binary; point
#     TESSERA_APPLICATIONS_DIRS at build/share/applications for the shell to list it)
#     With MIME_TYPES both .desktop files get `MimeType=a;b;` and `Exec=... %u` (`%U` with
#     MULTIPLE_URIS); AppModel.launchWithUrl() / handlerFor() and xdg-open then reach the app,
#     which receives the URI or file as its first non-option argument.
#   * install rules: bin, lib, share/applications/<id>.desktop (Exec = tessera-app-<name>),
#     share/icons/hicolor/scalable/apps/<id>.svg, plus <id>-dark.svg / <id>-tinted.svg when the
#     app has those variants (the icon provider looks for <stem>-dark/-tinted next to the icon)
#   * ctests (label app, app.<name>): app.<name>.shot (starts the app headless, renders,
#     fails on any QML warning), app.<name>.tst_* for tests/tst_*.qml (tessera-qmltest) and
#     tests/tst_*.cpp (QtTest, linked against the app library).

set(TESSERA_APPS_CMAKE_DIR "${CMAKE_CURRENT_LIST_DIR}")

# MimeType= value for a list of types: "a;b;". Arguments may be single types or
# ";"-separated strings (they arrive split); empty entries and duplicates are dropped.
# Fails on anything that is not type/subtype.
function(tessera_app_mime_value out)
    set(types "")
    foreach(one IN LISTS ARGN)
        string(STRIP "${one}" one)
        if(one STREQUAL "")
            continue()
        endif()
        if(NOT one MATCHES "^[A-Za-z0-9][A-Za-z0-9!#$&^_.+-]*/[A-Za-z0-9*][A-Za-z0-9!#$&^_.+*-]*$")
            message(FATAL_ERROR "tessera_add_app: MIME_TYPES entry '${one}' is not a type/subtype")
        endif()
        if(NOT one IN_LIST types)
            list(APPEND types "${one}")
        endif()
    endforeach()
    set(value "")
    foreach(t IN LISTS types)
        string(APPEND value "${t};")
    endforeach()
    set(${out} "${value}" PARENT_SCOPE)
endfunction()

# Write one .desktop file from app.desktop.in. Reads the APP_* variables of the caller
# (tessera_add_app) plus: exec, icon, mime ("a;b;" or empty), uri_code ("%u", "%U").
function(tessera_app_write_desktop path exec icon mime uri_code)
    set(APP_EXEC "${exec}")
    set(APP_ICON "${icon}")
    set(APP_EXTRA_LINES "")
    if(NOT mime STREQUAL "")
        string(APPEND APP_EXEC " ${uri_code}")
        set(APP_EXTRA_LINES "MimeType=${mime}\n")
    endif()
    configure_file("${TESSERA_APPS_CMAKE_DIR}/app.desktop.in" "${path}" @ONLY)
endfunction()

# Appearance variants of an app icon: sets <out> to "variant;source" pairs (flat list:
# dark <path> tinted <path>) for the variants that exist. `icon`, `dark` and `tinted` are
# relative to `dir`; empty dark/tinted mean "<icon stem>-dark.svg" / "-tinted.svg" if present.
# An explicitly named variant must exist.
function(tessera_app_icon_variants out dir icon dark tinted)
    get_filename_component(_icon_dir "${icon}" DIRECTORY)
    get_filename_component(_icon_stem "${icon}" NAME_WLE)
    if(_icon_dir)
        set(_icon_dir "${_icon_dir}/")
    endif()
    set(result "")
    foreach(variant dark tinted)
        set(given "${${variant}}")
        if(given)
            if(NOT EXISTS "${dir}/${given}")
                message(FATAL_ERROR "tessera_add_app: ICON_${variant} ${given} not found")
            endif()
            if(NOT given MATCHES "\\.svg$")
                message(FATAL_ERROR "tessera_add_app: icon variant ${given} must be an .svg")
            endif()
            list(APPEND result ${variant} "${dir}/${given}")
        elseif(EXISTS "${dir}/${_icon_dir}${_icon_stem}-${variant}.svg")
            list(APPEND result ${variant} "${dir}/${_icon_dir}${_icon_stem}-${variant}.svg")
        endif()
    endforeach()
    set(${out} "${result}" PARENT_SCOPE)
endfunction()

# Self-check of the .desktop generation (cmake -P, see tests/check_desktop.cmake).
if(TESSERA_BUILD_TESTS AND NOT CMAKE_SCRIPT_MODE_FILE)
    get_property(_tessera_app_cmake_tested GLOBAL PROPERTY TESSERA_APP_CMAKE_TESTED)
    if(NOT _tessera_app_cmake_tested)
        set_property(GLOBAL PROPERTY TESSERA_APP_CMAKE_TESTED TRUE)
        add_test(NAME apps.cmake_desktop
                 COMMAND "${CMAKE_COMMAND}" -DOUT=${CMAKE_BINARY_DIR}/test-cmake-desktop
                         -P "${TESSERA_APPS_CMAKE_DIR}/tests/check_desktop.cmake")
        set_tests_properties(apps.cmake_desktop PROPERTIES LABELS "apps;cmake" TIMEOUT 60)
    endif()
endif()

function(tessera_add_app)
    cmake_parse_arguments(PARSE_ARGV 0 ARG "NODISPLAY;DEV;MULTIPLE_URIS;NO_PREWARM;SUSPEND_IN_BACKGROUND" "NAME;TITLE;DESKTOP_ID;ICON;ICON_DARK;ICON_TINTED;COMMENT;CATEGORIES;SHOT_SCRIPT"
        "QML;SOURCES;LIBS;QT;KEYWORDS;MIME_TYPES")
    if(NOT ARG_NAME OR NOT ARG_NAME MATCHES "^[a-z][a-z0-9-]*$")
        message(FATAL_ERROR "tessera_add_app: NAME must match [a-z][a-z0-9-]* (got '${ARG_NAME}')")
    endif()
    get_filename_component(dir_name "${CMAKE_CURRENT_SOURCE_DIR}" NAME)
    if(NOT dir_name STREQUAL ARG_NAME AND NOT dir_name STREQUAL "_template")
        message(FATAL_ERROR "tessera_add_app: NAME '${ARG_NAME}' must equal the directory name '${dir_name}'")
    endif()
    # CamelCase module name: my-app -> MyApp
    string(REPLACE "-" ";" parts "${ARG_NAME}")
    set(camel "")
    foreach(p IN LISTS parts)
        string(SUBSTRING "${p}" 0 1 first)
        string(SUBSTRING "${p}" 1 -1 rest)
        string(TOUPPER "${first}" first)
        string(APPEND camel "${first}${rest}")
    endforeach()

    if(NOT ARG_TITLE)
        set(ARG_TITLE "${camel}")
    endif()
    if(NOT ARG_DESKTOP_ID)
        set(ARG_DESKTOP_ID "org.tessera.${camel}")
    endif()
    if(NOT ARG_ICON)
        set(ARG_ICON "assets/icon.svg")
    endif()
    if(NOT ARG_CATEGORIES)
        set(ARG_CATEGORIES "Utility;")
    endif()
    if(NOT EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${ARG_ICON}")
        message(FATAL_ERROR "tessera_add_app(${ARG_NAME}): icon ${ARG_ICON} not found (draw an original SVG)")
    endif()
    if(NOT ARG_ICON MATCHES "\\.svg$")
        message(FATAL_ERROR "tessera_add_app(${ARG_NAME}): ICON must be an .svg")
    endif()

    set(src "${CMAKE_CURRENT_SOURCE_DIR}")
    set(uri "TesseraApp.${camel}")
    set(lib "tessera_app_${ARG_NAME}")
    set(exe "tessera-app-${ARG_NAME}")

    if(ARG_QT)
        find_package(Qt6 REQUIRED COMPONENTS ${ARG_QT})
    endif()

    # QML files: aliased relative to qml/ so qml/Foo.qml is type Foo and qml/sub/Bar.qml is sub/Bar.qml.
    if(NOT ARG_QML)
        file(GLOB_RECURSE ARG_QML CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/qml/*.qml" "${src}/qml/*.js")
    endif()
    list(SORT ARG_QML)
    if(NOT "qml/Main.qml" IN_LIST ARG_QML)
        message(FATAL_ERROR "tessera_add_app(${ARG_NAME}): qml/Main.qml is required (root: Kit AppWindow)")
    endif()
    foreach(f IN LISTS ARG_QML)
        file(RELATIVE_PATH alias "${src}/qml" "${src}/${f}")
        set_source_files_properties("${f}" PROPERTIES QT_RESOURCE_ALIAS "${alias}")
    endforeach()

    file(GLOB_RECURSE asset_files CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/assets/*")
    list(SORT asset_files)

    if(NOT ARG_SOURCES)
        file(GLOB ARG_SOURCES CONFIGURE_DEPENDS RELATIVE "${src}" "${src}/src/*.cpp" "${src}/src/*.h")
        list(SORT ARG_SOURCES)
    endif()

    qt_add_library(${lib} SHARED)
    qt_add_qml_module(${lib}
        URI ${uri}
        VERSION 1.0
        OUTPUT_DIRECTORY "${TESSERA_QML_DIR}/TesseraApp/${camel}"
        QML_FILES ${ARG_QML}
        SOURCES ${ARG_SOURCES}
        RESOURCES ${asset_files}
        DEPENDENCIES QtQuick Tessera.Kit
    )
    add_dependencies(${lib} tessera_kit)
    target_include_directories(${lib} PUBLIC "$<BUILD_INTERFACE:${src}/src>")
    target_link_libraries(${lib} PUBLIC Qt6::Core Qt6::Gui Qt6::Qml Qt6::Quick tessera_kit ${ARG_LIBS})
    set(_do_install TRUE)
    if(ARG_DEV AND NOT TESSERA_INSTALL_DEV_APPS)
        set(_do_install FALSE)
    endif()
    if(_do_install)
        install(TARGETS ${lib} LIBRARY DESTINATION "${TESSERA_INSTALL_LIBDIR}")
        install(TARGETS ${lib}plugin LIBRARY DESTINATION "${TESSERA_INSTALL_QMLDIR}/TesseraApp/${camel}")
        install(DIRECTORY "${TESSERA_QML_DIR}/TesseraApp/${camel}/" DESTINATION "${TESSERA_INSTALL_QMLDIR}/TesseraApp/${camel}"
                FILES_MATCHING PATTERN "qmldir" PATTERN "*.qmltypes" PATTERN "assets" EXCLUDE)
    endif()

    # Executable: a generated main() that hands over to tessera::runApp.
    set(APP_DESKTOP_ID "${ARG_DESKTOP_ID}")
    set(APP_TITLE "${ARG_TITLE}")
    set(APP_MODULE "${uri}")
    configure_file("${TESSERA_APPS_CMAKE_DIR}/app_main.cpp.in" "${CMAKE_CURRENT_BINARY_DIR}/${exe}_main.cpp" @ONLY)
    add_executable(${exe} "${CMAKE_CURRENT_BINARY_DIR}/${exe}_main.cpp")
    target_link_libraries(${exe} PRIVATE tessera_apprunner ${lib})
    add_dependencies(${exe} ${lib}plugin tessera_kitplugin)
    if(_do_install)
        install(TARGETS ${exe} RUNTIME DESTINATION "${CMAKE_INSTALL_BINDIR}")
    endif()

    # .desktop files. Build tree: absolute Exec and Icon. Installed: PATH lookup and icon name.
    set(APP_NAME_FIELD "${ARG_TITLE}")
    set(APP_COMMENT "${ARG_COMMENT}")
    set(APP_CATEGORIES "${ARG_CATEGORIES}")
    set(_kw "")
    foreach(k IN LISTS ARG_KEYWORDS)
        string(APPEND _kw "${k};")
    endforeach()
    set(APP_KEYWORDS "${_kw}")
    set(APP_NODISPLAY "false")
    if(ARG_NODISPLAY)
        set(APP_NODISPLAY "true")
    endif()
    # X-Tessera-Module lets the shell start the app from its prewarmed host (tessera-apphost):
    # the host loads <module>/Main into an engine that is already warm. The app's library is
    # then loaded after QGuiApplication exists, which Qt WebEngine cannot take.
    set(APP_MODULE_LINE "X-Tessera-Module=${uri}\n")
    if(ARG_NO_PREWARM OR "WebEngineQuick" IN_LIST ARG_QT)
        set(APP_MODULE_LINE "")
    endif()
    if(ARG_SUSPEND_IN_BACKGROUND)
        string(APPEND APP_MODULE_LINE "X-Tessera-Suspend=true\n")
    endif()
    tessera_app_mime_value(_mime ${ARG_MIME_TYPES})
    if(ARG_MULTIPLE_URIS AND _mime STREQUAL "")
        message(FATAL_ERROR "tessera_add_app(${ARG_NAME}): MULTIPLE_URIS needs MIME_TYPES")
    endif()
    set(_uri_code "%u")
    if(ARG_MULTIPLE_URIS)
        set(_uri_code "%U")
    endif()
    set(_build_desktop "${CMAKE_BINARY_DIR}/share/applications/${ARG_DESKTOP_ID}.desktop")
    tessera_app_write_desktop("${_build_desktop}" "${CMAKE_BINARY_DIR}/bin/${exe}" "${src}/${ARG_ICON}"
                              "${_mime}" "${_uri_code}")
    set(_install_desktop "${CMAKE_CURRENT_BINARY_DIR}/${ARG_DESKTOP_ID}.desktop")
    tessera_app_write_desktop("${_install_desktop}" "${exe}" "${ARG_DESKTOP_ID}" "${_mime}" "${_uri_code}")
    tessera_app_icon_variants(_variants "${src}" "${ARG_ICON}" "${ARG_ICON_DARK}" "${ARG_ICON_TINTED}")
    if(_do_install)
        install(FILES "${_install_desktop}" DESTINATION "${CMAKE_INSTALL_DATADIR}/applications")
        install(FILES "${src}/${ARG_ICON}" DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps"
                RENAME "${ARG_DESKTOP_ID}.svg")
        while(_variants)
            list(POP_FRONT _variants _variant _variant_src)
            install(FILES "${_variant_src}" DESTINATION "${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps"
                    RENAME "${ARG_DESKTOP_ID}-${_variant}.svg")
        endwhile()
    endif()

    # ------------------------------------------------------------------ tests
    if(TESSERA_BUILD_TESTS)
        # Smoke: start the real executable headless, render a frame, write a PNG. Any QML
        # warning fails it (FAIL_REGULAR_EXPRESSION), so it also guards bindings/typos.
        set(shot_env ${TESSERA_TEST_ENV} "XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config" "TESSERA_APP_SHOT=${CMAKE_BINARY_DIR}/test-shots/app-${ARG_NAME}.png")
        if(ARG_SHOT_SCRIPT)
            list(APPEND shot_env "TESSERA_APP_SHOT_SCRIPT=${ARG_SHOT_SCRIPT}")
        endif()
        add_test(NAME "app.${ARG_NAME}.shot" COMMAND ${exe})
        set_tests_properties("app.${ARG_NAME}.shot" PROPERTIES
            LABELS "app;app.${ARG_NAME}"
            ENVIRONMENT "${shot_env}"
            FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
            TIMEOUT 120)

        file(GLOB qml_tests CONFIGURE_DEPENDS "${src}/tests/tst_*.qml")
        foreach(t IN LISTS qml_tests)
            get_filename_component(tname "${t}" NAME_WE)
            add_test(NAME "app.${ARG_NAME}.${tname}"
                     COMMAND tessera-qmltest -input "${t}" -import "${TESSERA_QML_DIR}")
            tessera_qml_test_env(_test_env "${t}")
            set_tests_properties("app.${ARG_NAME}.${tname}" PROPERTIES
                LABELS "app;app.${ARG_NAME};qml"
                ENVIRONMENT "${_test_env};XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config"
                FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
                # A hang guard, not a speed budget (browser, music, settings: 85-95 s idle).
                TIMEOUT 300)
        endforeach()

        file(GLOB cpp_tests CONFIGURE_DEPENDS "${src}/tests/tst_*.cpp")
        foreach(t IN LISTS cpp_tests)
            get_filename_component(tname "${t}" NAME_WE)
            set(texe "${lib}_${tname}")
            add_executable(${texe} "${t}")
            set_target_properties(${texe} PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests"
                                  QT_SKIP_DEFAULT_TESTCASE_DIRS TRUE)
            target_link_libraries(${texe} PRIVATE Qt6::Test ${lib})
            target_compile_definitions(${texe} PRIVATE
                QT_TESTCASE_SOURCEDIR="${src}/tests" QT_TESTCASE_BUILDDIR="${CMAKE_CURRENT_BINARY_DIR}")
            add_test(NAME "app.${ARG_NAME}.${tname}" COMMAND ${texe})
            set_tests_properties("app.${ARG_NAME}.${tname}" PROPERTIES
                LABELS "app;app.${ARG_NAME};cpp"
                ENVIRONMENT "${TESSERA_TEST_ENV};XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config"
                FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
                TIMEOUT 120)
        endforeach()
    endif()
endfunction()
