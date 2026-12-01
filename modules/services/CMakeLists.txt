# Tessera.Services — owned by the `services` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).

# Connectivity backends: optional at build time (a build host without the KF6
# libraries still gets a working shell whose Network/Bluetooth report
# available:false), optional at runtime (service missing -> available:false).
find_package(KF6NetworkManagerQt QUIET)
find_package(KF6BluezQt QUIET)
set(_services_kf6_libs)
if(KF6NetworkManagerQt_FOUND)
    list(APPEND _services_kf6_libs KF6::NetworkManagerQt)
endif()
if(KF6BluezQt_FOUND)
    list(APPEND _services_kf6_libs KF6::BluezQt)
endif()

tessera_module(services
    URI Tessera.Services
    DEPENDS Tessera.Core
    SINGLETONS CallStyle.qml
    QT DBus
    LIBS Qt6::DBus ${_services_kf6_libs}
)

if(KF6NetworkManagerQt_FOUND)
    target_compile_definitions(tessera_services PUBLIC TESSERA_HAVE_NETWORKMANAGERQT)
endif()
if(KF6BluezQt_FOUND)
    target_compile_definitions(tessera_services PUBLIC TESSERA_HAVE_BLUEZQT)
endif()

# ---------------------------------------------------------------------------
# Passcode = account password (docs/specs/biometrics.md part B).
# PAM is optional at build time: without libpam/headers PasscodeAuth reports
# backend "unavailable" (never locks anyone out) and the helper is not built.
find_library(TESSERA_PAM_LIBRARY pam)
find_path(TESSERA_PAM_INCLUDE_DIR security/pam_appl.h)
target_compile_definitions(tessera_services PRIVATE
    TESSERA_LIBEXECDIR="${CMAKE_INSTALL_FULL_LIBEXECDIR}")
if(TESSERA_PAM_LIBRARY AND TESSERA_PAM_INCLUDE_DIR)
    enable_language(C)
    target_sources(tessera_services PRIVATE helpers/pamconv.c helpers/pamconv.h)
    target_include_directories(tessera_services PRIVATE helpers ${TESSERA_PAM_INCLUDE_DIR})
    target_link_libraries(tessera_services PUBLIC ${TESSERA_PAM_LIBRARY})
    target_compile_definitions(tessera_services PUBLIC TESSERA_HAVE_PAM=1)

    # Setuid helper that changes the caller's own password (4.5). Built to
    # build/bin/tessera-chauthtok and installed to <libexecdir>/tessera; the
    # package sets the setuid bit (chmod 4755, abuild options="suid").
    add_executable(tessera-chauthtok helpers/tessera-chauthtok.c helpers/pamconv.c)
    set_target_properties(tessera-chauthtok PROPERTIES
        C_STANDARD 11 C_STANDARD_REQUIRED ON
        AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
        POSITION_INDEPENDENT_CODE ON)
    target_include_directories(tessera-chauthtok PRIVATE helpers ${TESSERA_PAM_INCLUDE_DIR})
    target_link_libraries(tessera-chauthtok PRIVATE ${TESSERA_PAM_LIBRARY})
    target_compile_options(tessera-chauthtok PRIVATE -fstack-protector-strong
        $<$<NOT:$<CONFIG:Debug>>:-D_FORTIFY_SOURCE=2>)
    target_link_options(tessera-chauthtok PRIVATE LINKER:-z,relro LINKER:-z,now)
    install(TARGETS tessera-chauthtok RUNTIME DESTINATION "${CMAKE_INSTALL_LIBEXECDIR}/tessera")

    foreach(_t tst_chauthtok tst_passcodeauth)
        if(TARGET tessera_services_${_t})
            target_include_directories(tessera_services_${_t} PRIVATE helpers ${TESSERA_PAM_INCLUDE_DIR})
        endif()
    endforeach()
    if(TARGET tessera_services_tst_chauthtok)
        add_dependencies(tessera_services_tst_chauthtok tessera-chauthtok)
        target_compile_definitions(tessera_services_tst_chauthtok PRIVATE
            TESSERA_CHAUTHTOK_BIN="$<TARGET_FILE:tessera-chauthtok>")
    endif()
else()
    message(STATUS "services: libpam not found, passcode PAM backend and tessera-chauthtok disabled")
endif()
