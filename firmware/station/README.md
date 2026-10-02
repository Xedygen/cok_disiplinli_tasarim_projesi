# Charging station firmware (Module C)

IR beacon that the robot homes on. If the beacon is a plain 555/oscillator circuit, this folder just documents the
circuit and the coding scheme, and the hardware lives in `hardware/electrical/`.

- Requirements: R-C-1/2 in [requirements.md](../../docs/requirements.md)
- Link: L3 in [interfaces.md](../../docs/interfaces.md)

The charging indicator is driven by the charger IC's CHG/STAT pin in hardware, never by firmware (R-C-6).
