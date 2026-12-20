# Charging station firmware (Module C)

IR beacon that the robot homes on. If the beacon is a plain 555/oscillator circuit, this folder just documents the
circuit and the coding scheme, and the hardware lives in `hardware/electrical/`.

- Requirements: R-C-1/2 in [requirements.md](../../docs/requirements.md)
- Link: L3 in [interfaces.md](../../docs/interfaces.md)

The charging indicator is driven by the charger IC's CHG/STAT pin in hardware, never by firmware (R-C-6).

## Hardware (hardware/mechanical/build_station.py)

- 3 × IR LEDs (5 mm, 940 nm) in the tower, pointing at the robot's receivers (Z = 146.5 mm, 0° and ±25°).
  Drive them with 38 kHz bursts: 600 µs on, 600 µs off (L3), through a transistor; the robot's VS1838B receivers ignore a
  continuous carrier.
- 3 × pogo pins: +V (station DC through a polyfuse, so the exposed pin is current-limited), detect (tied to GND), GND.
- 50 × 70 perfboard standing on the back panel inside the tower for the beacon driver; DC jack in the right side wall;
  power LED on top.
