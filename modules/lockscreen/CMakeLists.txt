# Tessera.LockScreen — owned by the `lockscreen` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(lockscreen
    URI Tessera.LockScreen
    DEPENDS Tessera.Core Tessera.Wallpaper Tessera.Notifications Tessera.Services
)

# PAM is optional at build time: without libpam/headers the real backend reports
# "unavailable" and the passcode is never enforced (mock mode is unaffected).
find_library(TESSERA_PAM_LIBRARY pam)
find_path(TESSERA_PAM_INCLUDE_DIR security/pam_appl.h)
if(TESSERA_PAM_LIBRARY AND TESSERA_PAM_INCLUDE_DIR)
    target_link_libraries(tessera_lockscreen PUBLIC ${TESSERA_PAM_LIBRARY})
    target_include_directories(tessera_lockscreen PUBLIC ${TESSERA_PAM_INCLUDE_DIR})
    target_compile_definitions(tessera_lockscreen PUBLIC TESSERA_HAVE_PAM=1)
else()
    message(STATUS "lockscreen: libpam not found, passcode PAM backend disabled")
endif()

# PAM service for the passcode (absolute destination: honours DESTDIR).
install(FILES ${CMAKE_SOURCE_DIR}/packaging/pam.d/tessera DESTINATION /etc/pam.d)
