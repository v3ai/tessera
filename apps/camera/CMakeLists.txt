# QR codes in the preview (eSIM activation codes, src/codescanner.h); without it the camera does not scan.
find_package(ZXing CONFIG QUIET)
set(_camera_libs Qt6::Multimedia Qt6::DBus)
if(ZXing_FOUND)
    list(APPEND _camera_libs ZXing::ZXing)
endif()

tessera_add_app(
    NAME camera
    TITLE "Camera"
    DESKTOP_ID org.tessera.Camera
    ICON assets/icon.svg
    CATEGORIES "Graphics;Photography;Video;AudioVideo;"
    COMMENT "Take photos and record video"
    KEYWORDS camera photo video picture record
    QT Multimedia DBus
    LIBS ${_camera_libs}
    SHOT_SCRIPT "[{\"wait\":300},{\"tap\":[200,300]},{\"wait\":300}]"
)

if(ZXing_FOUND)
    target_compile_definitions(tessera_app_camera PRIVATE CAMERA_HAVE_ZXING)
    if(TARGET tessera_app_camera_tst_codescanner)
        target_compile_definitions(tessera_app_camera_tst_codescanner PRIVATE CAMERA_TEST_ZXING)
    endif()
endif()
message(STATUS "Camera: QR scanning (zxing-cpp) ${ZXing_FOUND}")

# Camera check for the phone (README "Camera check"): /usr/share/tessera/camera/fp4-camera-check.sh
# Plus the benchmark and the calibration capture (README "Diagnosing on the phone"); analyze_raw.py
# runs on the computer, not the phone.
install(PROGRAMS tools/fp4-camera-check.sh tools/fp4-camera-bench.sh tools/fp4-camera-calibrate.sh
        DESTINATION "${CMAKE_INSTALL_DATADIR}/tessera/camera")

# The phone kit against fake cam / gst-launch binaries, and analyze_raw.py against synthetic Bayer frames.
if(TESSERA_BUILD_TESTS)
    add_test(NAME app.camera.kit
             COMMAND sh "${CMAKE_CURRENT_SOURCE_DIR}/tools/tests/kit_test.sh" "${CMAKE_CURRENT_SOURCE_DIR}/tools")
    set_tests_properties(app.camera.kit PROPERTIES LABELS "app;app.camera" TIMEOUT 180)
    find_program(TESSERA_PYTHON3 python3)
    if(TESSERA_PYTHON3)
        add_test(NAME app.camera.analyze_raw
                 COMMAND "${TESSERA_PYTHON3}" -I -B "${CMAKE_CURRENT_SOURCE_DIR}/tools/tests/test_analyze_raw.py")
        set_tests_properties(app.camera.analyze_raw PROPERTIES LABELS "app;app.camera" TIMEOUT 120 SKIP_RETURN_CODE 77)
    endif()
endif()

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
