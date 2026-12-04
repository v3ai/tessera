# tessera-appimage: install, run and remove AppImages as ordinary apps (README.md). OWNED BY CORE.
# Only QtCore: Files, Browser and the shell run it as a program.
add_library(tessera_appimage STATIC appimagestore.cpp appimagestore.h)
target_include_directories(tessera_appimage PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}")
target_link_libraries(tessera_appimage PUBLIC Qt6::Core)
set_target_properties(tessera_appimage PROPERTIES POSITION_INDEPENDENT_CODE ON)  # linked into app libraries

add_executable(tessera-appimage main.cpp)
target_link_libraries(tessera-appimage PRIVATE tessera_appimage)
install(TARGETS tessera-appimage RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})

if(TESSERA_BUILD_TESTS)
    qt_add_executable(tst_appimage tests/tst_appimage.cpp)
    target_link_libraries(tst_appimage PRIVATE tessera_appimage Qt6::Test)
    target_compile_definitions(tst_appimage PRIVATE
        TESSERA_APPIMAGE_TOOL="$<TARGET_FILE:tessera-appimage>")
    add_dependencies(tst_appimage tessera-appimage)
    add_test(NAME appimage.tst_appimage COMMAND tst_appimage)
    set_tests_properties(appimage.tst_appimage PROPERTIES LABELS "appimage" TIMEOUT 120)
endif()
