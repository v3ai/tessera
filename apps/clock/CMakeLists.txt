tessera_add_app(
    NAME clock
    TITLE "Clock"
    DESKTOP_ID org.tessera.Clock
    ICON assets/icon.svg
    CATEGORIES "Utility;Clock;"
    COMMENT "World clock, alarms, stopwatch and timers"
    KEYWORDS clock alarm timer stopwatch time world
    LIBS Qt6::DBus
)
