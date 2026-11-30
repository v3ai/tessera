# Integration: telephony read-only properties

Telephony.callState and Telephony.available are read-only (ModemManager model).

- power.tst_power and statusbar.tst_statusbar now drive state through the
  Telephony mock API (simulateIncomingCall, accept, simulateRemoteHangup,
  simulateSignal, simulateSimPresent, simulateModemPresent, resetMock).
- Added mock hooks simulateModemPresent(bool) and simulateSimPresent(bool).
- PowerLayer.qml assigned Telephony.callState from the incoming-call card; it
  now calls Telephony.accept() / Telephony.hangup().
- No other production QML assigns the read-only properties.
