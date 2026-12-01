# cmake -DDIR=<qml dir> -P check_qml_types.cmake
# Fails when a QML file instantiates a Qt type whose C++ class redeclares an Item member: Qt 6.12
# logs "Member enabled of the object QQuickPinchArea overrides a member of the base object" as soon
# as such a type loads (seen on the phone), and the desktop Qt used for the tests does not, so the
# QML warning checks cannot catch it. Use a PinchHandler instead of PinchArea.
file(GLOB_RECURSE files "${DIR}/*.qml")
set(bad "")
foreach(f IN LISTS files)
    file(STRINGS "${f}" hits REGEX "(^|[^A-Za-z0-9_.])PinchArea[ \t]*{")
    if(hits)
        list(APPEND bad "${f}")
    endif()
endforeach()
if(bad)
    message(FATAL_ERROR "PinchArea redeclares Item.enabled (Qt 6.12 warning); use PinchHandler: ${bad}")
endif()
