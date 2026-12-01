# Tessera.Power — owned by the `power` module agent (see README.md).
# Files are discovered automatically (qml/*.qml, src/*.{h,cpp}, assets/**, tests/tst_*).
tessera_module(power
    URI Tessera.Power
    SINGLETONS PowerStyle.qml
    DEPENDS Tessera.Core Tessera.Services
    QT DBus
    LIBS Qt6::DBus
)

# KMS display power (QPlatformScreen::setPowerState) needs Qt's private QPA
# headers (qt6-qtbase-private-dev). Optional: without them the controller
# falls back to backlight / fbdev and reports that in dpmsBackend.
get_target_property(_gui_incs Qt6::Gui INTERFACE_INCLUDE_DIRECTORIES)
set(_qpa_dir "")
foreach(_d IN LISTS _gui_incs)
    if(EXISTS "${_d}/${Qt6Gui_VERSION}/QtGui/qpa/qplatformscreen.h")
        set(_qpa_dir "${_d}/${Qt6Gui_VERSION}")
    endif()
endforeach()
if(_qpa_dir)
    message(STATUS "power: Qt QPA headers found, KMS display power enabled")
    target_include_directories(tessera_power PRIVATE "${_qpa_dir}" "${_qpa_dir}/QtGui")
    target_compile_definitions(tessera_power PRIVATE TESSERA_HAVE_QPA=1)
else()
    message(STATUS "power: Qt QPA headers not installed, KMS display power disabled")
endif()
