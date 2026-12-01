tessera_seam_helper(contacts_writer SOURCES contacts_writer.cpp LIBS tessera_app_contacts)
tessera_seam_test(contacts NO_MOCK SOURCES tst_seam_contacts.cpp LIBS tessera_app_phone tessera_app_messages)
add_dependencies(tessera_seam_contacts tessera_seam_contacts_writer)
tessera_seam_test(mpris NO_MOCK SOURCES tst_seam_mpris.cpp LIBS tessera_services tessera_app_music)

tessera_seam_helper(notifd SOURCES notifd.cpp LIBS tessera_notifications tessera_core)
tessera_seam_test(notifications NO_MOCK SOURCES tst_seam_notifications.cpp
    LIBS tessera_app_messages tessera_app_reminders tessera_app_clock tessera_core)
add_dependencies(tessera_seam_notifications tessera_seam_notifd)

tessera_seam_test(settings NO_MOCK SOURCES tst_seam_settings.cpp
    LIBS tessera_app_settings tessera_search tessera_core DEFS "")
add_dependencies(tessera_seam_settings tessera-app-settings)
tessera_seam_test(photos NO_MOCK SOURCES tst_seam_photos.cpp LIBS tessera_app_camera tessera_app_photos)
tessera_seam_test(catalog NO_MOCK SOURCES tst_seam_catalog.cpp LIBS tessera_core)
