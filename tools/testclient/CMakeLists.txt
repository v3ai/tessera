add_executable(tessera-testclient main.cpp)
target_link_libraries(tessera-testclient PRIVATE Qt6::Gui)

install(TARGETS tessera-testclient RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
