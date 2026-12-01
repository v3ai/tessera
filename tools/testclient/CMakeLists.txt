add_executable(tessera-testclient main.cpp)
target_link_libraries(tessera-testclient PRIVATE Qt6::Gui)

# tessera-idleclient: a raw-protocol client (xdg-shell + shm + zwp_idle_inhibitor_v1)
# standing in for a video player. Built when wayland-scanner, libwayland-client
# and the protocol XML are available.
find_program(WAYLAND_SCANNER wayland-scanner)
find_package(PkgConfig QUIET)
set(_wlp_dir "")
foreach(_d /usr/share/wayland-protocols /usr/local/share/wayland-protocols)
    if(EXISTS "${_d}/unstable/idle-inhibit/idle-inhibit-unstable-v1.xml"
       AND EXISTS "${_d}/stable/xdg-shell/xdg-shell.xml")
        set(_wlp_dir "${_d}")
    endif()
endforeach()
if(PkgConfig_FOUND AND WAYLAND_SCANNER AND _wlp_dir)
    pkg_check_modules(WAYLAND_CLIENT QUIET IMPORTED_TARGET wayland-client)
endif()
if(WAYLAND_CLIENT_FOUND)
    enable_language(C)
    set(_gen "${CMAKE_CURRENT_BINARY_DIR}")
    set(_srcs "")
    foreach(_p "unstable/idle-inhibit/idle-inhibit-unstable-v1" "stable/xdg-shell/xdg-shell")
        get_filename_component(_n "${_p}" NAME)
        add_custom_command(OUTPUT "${_gen}/${_n}-client-protocol.h" "${_gen}/${_n}-protocol.c"
            COMMAND "${WAYLAND_SCANNER}" client-header "${_wlp_dir}/${_p}.xml" "${_gen}/${_n}-client-protocol.h"
            COMMAND "${WAYLAND_SCANNER}" private-code "${_wlp_dir}/${_p}.xml" "${_gen}/${_n}-protocol.c"
            DEPENDS "${_wlp_dir}/${_p}.xml")
        list(APPEND _srcs "${_gen}/${_n}-protocol.c" "${_gen}/${_n}-client-protocol.h")
    endforeach()
    add_executable(tessera-idleclient idleclient.c ${_srcs})
    target_include_directories(tessera-idleclient PRIVATE "${_gen}")
    target_link_libraries(tessera-idleclient PRIVATE PkgConfig::WAYLAND_CLIENT)
    set_property(GLOBAL PROPERTY TESSERA_HAVE_IDLECLIENT ON)
endif()

install(TARGETS tessera-testclient RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
