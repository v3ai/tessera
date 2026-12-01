tessera_add_app(
    NAME music
    TITLE "Music"
    DESKTOP_ID org.tessera.Music
    ICON assets/icon.svg
    CATEGORIES "AudioVideo;Audio;Music;Player;"
    COMMENT "Play the music on your phone"
    KEYWORDS music songs albums artists playlists audio player
    QT Multimedia DBus Concurrent
    LIBS Qt6::Multimedia Qt6::DBus Qt6::Concurrent
)
