# ctest apps.cmake_desktop: the .desktop generation of tessera_add_app().
#   cmake -DOUT=<scratch dir> -P check_desktop.cmake
# Writes desktop files through the same helpers tessera_add_app() uses and checks
# the MimeType= line and the %u / %U Exec argument, and the icon variant lookup.
if(NOT OUT)
    message(FATAL_ERROR "pass -DOUT=<dir>")
endif()
get_filename_component(_here "${CMAKE_CURRENT_LIST_FILE}" DIRECTORY)
include("${_here}/../TesseraApp.cmake")
# include() sets TESSERA_APPS_CMAKE_DIR from the included file's directory.
file(REMOVE_RECURSE "${OUT}")
file(MAKE_DIRECTORY "${OUT}")

set(APP_NAME_FIELD "Phone")
set(APP_COMMENT "")
set(APP_CATEGORIES "Utility;")
set(APP_KEYWORDS "")
set(APP_NODISPLAY "false")
set(APP_DESKTOP_ID "org.example.Phone")

function(expect_line file regex what)
    file(STRINGS "${file}" lines REGEX "${regex}")
    if(NOT lines)
        file(READ "${file}" content)
        message(FATAL_ERROR "${what}: no line matching '${regex}' in ${file}:\n${content}")
    endif()
endfunction()
function(expect_no_line file regex what)
    file(STRINGS "${file}" lines REGEX "${regex}")
    if(lines)
        message(FATAL_ERROR "${what}: unexpected line '${lines}' in ${file}")
    endif()
endfunction()

# 1. Scheme handler, one type given as a ";"-terminated string (as the spec writes it).
tessera_app_mime_value(mime "x-scheme-handler/tel;")
if(NOT mime STREQUAL "x-scheme-handler/tel;")
    message(FATAL_ERROR "mime value: got '${mime}'")
endif()
tessera_app_write_desktop("${OUT}/build.desktop" "/build/bin/tessera-app-phone" "/src/icon.svg" "${mime}" "%u")
expect_line("${OUT}/build.desktop" "^MimeType=x-scheme-handler/tel;$" "build tree MimeType")
expect_line("${OUT}/build.desktop" "^Exec=/build/bin/tessera-app-phone %u$" "build tree Exec %u")
tessera_app_write_desktop("${OUT}/install.desktop" "tessera-app-phone" "org.example.Phone" "${mime}" "%u")
expect_line("${OUT}/install.desktop" "^MimeType=x-scheme-handler/tel;$" "installed MimeType")
expect_line("${OUT}/install.desktop" "^Exec=tessera-app-phone %u$" "installed Exec %u")
expect_line("${OUT}/install.desktop" "^X-Tessera-App=true$" "template body kept")

# 2. Several types, as a list and as one string, duplicates dropped; %U for many files.
tessera_app_mime_value(mime image/jpeg "image/png;image/webp;" image/jpeg)
if(NOT mime STREQUAL "image/jpeg;image/png;image/webp;")
    message(FATAL_ERROR "mime list: got '${mime}'")
endif()
tessera_app_write_desktop("${OUT}/photos.desktop" "tessera-app-photos" "org.example.Photos" "${mime}" "%U")
expect_line("${OUT}/photos.desktop" "^MimeType=image/jpeg;image/png;image/webp;$" "multi MimeType")
expect_line("${OUT}/photos.desktop" "^Exec=tessera-app-photos %U$" "Exec %U")

# 3. No types: no MimeType line and no field code (apps without handlers are unchanged).
tessera_app_mime_value(mime)
tessera_app_write_desktop("${OUT}/plain.desktop" "tessera-app-notes" "org.example.Notes" "${mime}" "%u")
expect_no_line("${OUT}/plain.desktop" "^MimeType=" "plain app")
# No module line either (NO_PREWARM, Qt WebEngine apps): the app is always exec'd.
expect_no_line("${OUT}/plain.desktop" "^X-Tessera-Module=" "app without a module line")
expect_no_line("${OUT}/plain.desktop" "^X-Tessera-Suspend=" "app without a suspend line")

# 3b. The module (prewarmed host) and suspend keys, as tessera_add_app() passes them, and the
# MimeType line still after them.
set(APP_MODULE_LINE "X-Tessera-Module=TesseraApp.Notes\nX-Tessera-Suspend=true\n")
tessera_app_write_desktop("${OUT}/hosted.desktop" "tessera-app-notes" "org.example.Notes" "text/plain;" "%u")
expect_line("${OUT}/hosted.desktop" "^X-Tessera-Module=TesseraApp.Notes$" "module line")
expect_line("${OUT}/hosted.desktop" "^X-Tessera-Suspend=true$" "suspend line")
expect_line("${OUT}/hosted.desktop" "^MimeType=text/plain;$" "MimeType after the module line")
set(APP_MODULE_LINE "")
expect_line("${OUT}/plain.desktop" "^Exec=tessera-app-notes$" "plain Exec")


# 4. Icon appearance variants (installed as <id>-dark.svg / <id>-tinted.svg).
file(MAKE_DIRECTORY "${OUT}/app/assets" "${OUT}/app/art")
file(WRITE "${OUT}/app/assets/icon.svg" "<svg/>")
tessera_app_icon_variants(v "${OUT}/app" "assets/icon.svg" "" "")
if(NOT v STREQUAL "")
    message(FATAL_ERROR "icon variants without files: got '${v}'")
endif()
file(WRITE "${OUT}/app/assets/icon-dark.svg" "<svg/>")
file(WRITE "${OUT}/app/assets/icon-tinted.svg" "<svg/>")
tessera_app_icon_variants(v "${OUT}/app" "assets/icon.svg" "" "")
if(NOT v STREQUAL "dark;${OUT}/app/assets/icon-dark.svg;tinted;${OUT}/app/assets/icon-tinted.svg")
    message(FATAL_ERROR "icon variants by convention: got '${v}'")
endif()
file(WRITE "${OUT}/app/art/night.svg" "<svg/>")
tessera_app_icon_variants(v "${OUT}/app" "assets/icon.svg" "art/night.svg" "")
if(NOT v STREQUAL "dark;${OUT}/app/art/night.svg;tinted;${OUT}/app/assets/icon-tinted.svg")
    message(FATAL_ERROR "explicit ICON_DARK: got '${v}'")
endif()
file(WRITE "${OUT}/app/logo.svg" "<svg/>")
file(WRITE "${OUT}/app/logo-tinted.svg" "<svg/>")
tessera_app_icon_variants(v "${OUT}/app" "logo.svg" "" "")
if(NOT v STREQUAL "tinted;${OUT}/app/logo-tinted.svg")
    message(FATAL_ERROR "icon variants beside a top-level icon: got '${v}'")
endif()

message(STATUS "tessera_add_app desktop generation and icon variants OK")
