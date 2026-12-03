tessera_add_app(
    NAME weather
    SUSPEND_IN_BACKGROUND
    TITLE "Weather"
    DESKTOP_ID org.tessera.Weather
    ICON assets/icon.svg
    CATEGORIES "Science;Utility;"
    COMMENT "Forecasts for the places you care about"
    KEYWORDS weather forecast temperature rain wind sun
    QT Network
    LIBS Qt6::Network
)
