# Robot firmware (Modules A, C-docking, E)

Balance loop, motion commands, autonomous docking and telemetry.

- Requirements: R-A-*, R-B-3/4, R-C-2/3/5, R-D-2 in [requirements.md](../../docs/requirements.md)
- Links: receives L1 (glove), sends L2 (phone), uses L3 (IR beacon) in [interfaces.md](../../docs/interfaces.md)
- Open decisions: D1 MCU, D5 controller ([architecture.md](../../docs/architecture.md#open-decisions))

Rules: nothing may block the balance loop. Motor output cuts on fault (tilt past recovery, lost IMU).
Tuning constants live in one file so they can be frozen at the `final-eval` tag.
