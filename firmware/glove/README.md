# Glove firmware (Module B)

IMU sensing, per-user calibration, five-command classification, wireless send.

- Requirements: R-B-1..5, R-SAF-4 in [requirements.md](../../docs/requirements.md)
- Link: sends L1 in [interfaces.md](../../docs/interfaces.md)
- Decided: D2 ESP-NOW, D4 IMU only ([architecture.md](../../docs/architecture.md#open-decisions))

Calibration values are frozen before the final test. Never wear the glove while it is USB-connected to a mains device.
