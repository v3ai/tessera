# Tests for the project website (site/): its JavaScript in QJSEngine (tst_sitejs) and the
# site data (scripts/site-build.py --check, registered in the root CMakeLists as site.build).
add_executable(tst_sitejs tst_sitejs.cpp)
target_link_libraries(tst_sitejs PRIVATE Qt6::Core Qt6::Qml Qt6::Test)
target_compile_definitions(tst_sitejs PRIVATE SITE_DIR="${CMAKE_SOURCE_DIR}/site")
set_target_properties(tst_sitejs PROPERTIES AUTOMOC ON RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/tests")
add_test(NAME site.js COMMAND tst_sitejs)
set_tests_properties(site.js PROPERTIES LABELS "site" TIMEOUT 120)
