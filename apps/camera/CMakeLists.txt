tessera_add_app(
    NAME camera
    TITLE "Camera"
    DESKTOP_ID org.tessera.Camera
    ICON assets/icon.svg
    CATEGORIES "Graphics;Photography;Video;AudioVideo;"
    COMMENT "Take photos and record video"
    KEYWORDS camera photo video picture record
    QT Multimedia DBus
    LIBS Qt6::Multimedia Qt6::DBus
    SHOT_SCRIPT "[{\"wait\":300},{\"tap\":[200,300]},{\"wait\":300}]"
)

# Camera check for the phone (README "Camera check"): /usr/share/tessera/camera/fp4-camera-check.sh
install(PROGRAMS tools/fp4-camera-check.sh DESTINATION "${CMAKE_INSTALL_DATADIR}/tessera/camera")

# The real QtMultimedia backend must load and degrade to "No camera available" without warnings
# (CI has no camera; a developer machine with one just shows its feed).
if(TESSERA_BUILD_TESTS)
    add_test(NAME app.camera.real_backend COMMAND tessera-app-camera)
    set_tests_properties(app.camera.real_backend PROPERTIES
        LABELS "app;app.camera"
        ENVIRONMENT "${TESSERA_TEST_ENV};XDG_CONFIG_HOME=${CMAKE_BINARY_DIR}/test-config;TESSERA_APP_SHOT=${CMAKE_BINARY_DIR}/test-shots/app-camera-real.png;TESSERA_CAMERA_REAL=1;TESSERA_CAMERA_LOG_FILE=0;TESSERA_APP_SHOT_SCRIPT=[{\"wait\":400},{\"expect\":{\"objectName\":\"cameraScreen\",\"property\":\"recording\",\"value\":false}}]"
        FAIL_REGULAR_EXPRESSION "${TESSERA_TEST_FAIL_REGEX}"
        TIMEOUT 120)
endif()

# No Qt types that redeclare Item members (Qt 6.12 warns at load; the desktop Qt does not).
if(TESSERA_BUILD_TESTS)
    add_test(NAME app.camera.qml_types
             COMMAND "${CMAKE_COMMAND}" -DDIR=${CMAKE_CURRENT_SOURCE_DIR}/qml
                     -P ${CMAKE_CURRENT_SOURCE_DIR}/tests/check_qml_types.cmake)
    set_tests_properties(app.camera.qml_types PROPERTIES LABELS "app;app.camera")
endif()
