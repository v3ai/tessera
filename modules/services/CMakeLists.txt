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
