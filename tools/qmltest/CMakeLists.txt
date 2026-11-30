add_executable(tessera-qmltest main.cpp)
target_compile_definitions(tessera-qmltest PRIVATE TESSERA_BUILD_QML_DIR="${TESSERA_QML_DIR}")
target_link_libraries(tessera-qmltest PRIVATE Qt6::QuickTest Qt6::Quick Qt6::Qml tessera_core)
