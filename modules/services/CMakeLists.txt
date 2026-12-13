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

    # Tests through a real libpam with the shipped service files (packaging/pam.d), pam_unix
    # replaced by tests/pam/pam_tessera_test.so (a password file instead of /etc/shadow; changing
    # a real password needs root). Each test gets its own PAM directory and password file, and its
    # own build of the helper that reads services from there (pam_start_confdir). Nothing here is
    # installed. Needs pam_start_confdir (Linux-PAM >= 1.4); otherwise the tests skip these cases.
    include(CheckSymbolExists)
    set(CMAKE_REQUIRED_INCLUDES ${TESSERA_PAM_INCLUDE_DIR})
    set(CMAKE_REQUIRED_LIBRARIES ${TESSERA_PAM_LIBRARY})
    check_symbol_exists(pam_start_confdir "security/pam_appl.h" TESSERA_HAVE_PAM_START_CONFDIR)
    unset(CMAKE_REQUIRED_INCLUDES)
    unset(CMAKE_REQUIRED_LIBRARIES)
    if(TESSERA_HAVE_PAM_START_CONFDIR AND TARGET tessera_services_tst_chauthtok)
        target_compile_definitions(tessera_services PRIVATE TESSERA_HAVE_PAM_START_CONFDIR=1)
        add_library(pam_tessera_test MODULE tests/pam/pam_tessera_test.c)
        set_target_properties(pam_tessera_test PROPERTIES PREFIX "" C_STANDARD 11
            AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
            LIBRARY_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/test-pam")
        target_include_directories(pam_tessera_test PRIVATE ${TESSERA_PAM_INCLUDE_DIR})
        target_link_libraries(pam_tessera_test PRIVATE ${TESSERA_PAM_LIBRARY})

        set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS
            "${CMAKE_SOURCE_DIR}/packaging/pam.d/tessera" "${CMAKE_SOURCE_DIR}/packaging/pam.d/tessera-passwd")
        foreach(_t tst_chauthtok tst_passcodeauth tst_authservice)
            if(NOT TARGET tessera_services_${_t})
                continue()
            endif()
            set(_dir "${CMAKE_CURRENT_BINARY_DIR}/test-pam/${_t}")
            foreach(_svc tessera tessera-passwd)
                file(READ "${CMAKE_SOURCE_DIR}/packaging/pam.d/${_svc}" _conf)
                string(REPLACE "pam_unix.so" "$<TARGET_FILE:pam_tessera_test> db=${_dir}/passwords" _conf "${_conf}")
                file(GENERATE OUTPUT "${_dir}/pam.d/${_svc}" CONTENT "${_conf}")
            endforeach()
            add_executable(tessera-chauthtok-${_t} helpers/tessera-chauthtok.c helpers/pamconv.c)
            set_target_properties(tessera-chauthtok-${_t} PROPERTIES C_STANDARD 11 C_STANDARD_REQUIRED ON
                AUTOMOC OFF AUTOUIC OFF AUTORCC OFF
                RUNTIME_OUTPUT_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/test-pam")
            target_include_directories(tessera-chauthtok-${_t} PRIVATE helpers ${TESSERA_PAM_INCLUDE_DIR})
            target_link_libraries(tessera-chauthtok-${_t} PRIVATE ${TESSERA_PAM_LIBRARY})
            target_compile_definitions(tessera-chauthtok-${_t} PRIVATE
                TESSERA_CHAUTHTOK_TEST_CONFDIR="${_dir}/pam.d")
            add_dependencies(tessera_services_${_t} tessera-chauthtok-${_t} pam_tessera_test)
            target_compile_definitions(tessera_services_${_t} PRIVATE
                TESSERA_TEST_PAM_DIR="${_dir}"
                TESSERA_TEST_CHAUTHTOK="$<TARGET_FILE:tessera-chauthtok-${_t}>"
                TESSERA_SHIPPED_PAM_DIR="${CMAKE_SOURCE_DIR}/packaging/pam.d")
        endforeach()
    endif()
else()
    message(STATUS "services: libpam not found, passcode PAM backend and tessera-chauthtok disabled")
endif()

# ---------------------------------------------------------------------------
# Face unlock (docs/specs/biometrics.md part A).
# tessera_facecore: OpenCV-free maths + the FaceEngine1 object behind interfaces;
# always built, so the host tests run without OpenCV or libcamera.
add_library(tessera_facecore STATIC
    faced/facecore.cpp faced/facecore.h faced/faceengine.cpp faced/faceengine.h
    faced/frameprep.cpp faced/frameprep.h)
set_target_properties(tessera_facecore PROPERTIES POSITION_INDEPENDENT_CODE ON)
target_include_directories(tessera_facecore PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/faced")
target_link_libraries(tessera_facecore PUBLIC Qt6::Core Qt6::Gui Qt6::DBus)
foreach(_t tst_facecore tst_faceengine tst_frameprep tst_authservice)
    if(TARGET tessera_services_${_t})
        target_link_libraries(tessera_services_${_t} PRIVATE tessera_facecore)
    endif()
endforeach()

# tessera-faced: only where OpenCV (dnn + objdetect) and libcamera are found
# (Ubuntu: libopencv-dev libcamera-dev); skipped cleanly elsewhere.
find_package(OpenCV 4.8 QUIET COMPONENTS core imgproc dnn objdetect)
find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
    pkg_check_modules(TESSERA_LIBCAMERA QUIET IMPORTED_TARGET libcamera)
endif()
if(OpenCV_FOUND AND TESSERA_LIBCAMERA_FOUND)
    add_executable(tessera-faced
        faced/main.cpp
        faced/camera_libcamera.cpp faced/camera_libcamera.h
        faced/model_opencv.cpp faced/model_opencv.h
        # big-core pinning: the cpufreq cluster probe of core (Qt Core only; faced does not link core)
        "${CMAKE_SOURCE_DIR}/modules/core/src/cputopology.cpp")
    target_link_libraries(tessera-faced PRIVATE tessera_facecore ${OpenCV_LIBS} PkgConfig::TESSERA_LIBCAMERA)
    target_include_directories(tessera-faced PRIVATE ${OpenCV_INCLUDE_DIRS} "${CMAKE_SOURCE_DIR}/modules/core/src")
    # libcamera's headers use `signals` as an identifier.
    target_compile_definitions(tessera-faced PRIVATE QT_NO_KEYWORDS
        TESSERA_FACE_MODELS_DIR="${CMAKE_INSTALL_FULL_DATADIR}/tessera/face")
    install(TARGETS tessera-faced RUNTIME DESTINATION "${CMAKE_INSTALL_LIBEXECDIR}/tessera")
    set(TESSERA_FACED_EXEC "${CMAKE_INSTALL_FULL_LIBEXECDIR}/tessera/tessera-faced")
    configure_file(faced/org.tessera.FaceEngine1.service.in
        "${CMAKE_CURRENT_BINARY_DIR}/org.tessera.FaceEngine1.service" @ONLY)
    install(FILES "${CMAKE_CURRENT_BINARY_DIR}/org.tessera.FaceEngine1.service"
        DESTINATION "${CMAKE_INSTALL_DATADIR}/dbus-1/services")
    message(STATUS "services: building tessera-faced (OpenCV ${OpenCV_VERSION}, libcamera ${TESSERA_LIBCAMERA_VERSION})")
else()
    message(STATUS "services: OpenCV (dnn, objdetect) or libcamera not found, tessera-faced not built")
endif()
