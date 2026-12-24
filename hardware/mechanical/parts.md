# Purchased parts: dimensions for CAD

Measured values beat datasheet values. When a part arrives, check the starred (*) numbers with calipers and fix this
file before printing.

## TT gear motor, 6 V 250 RPM, 1:48, double shaft (Robotistan 12701)

Reference model: [ref/tt-motor.step](ref/tt-motor.step) / [.stl](ref/tt-motor.stl), from
[Adafruit_CAD_Parts](https://github.com/adafruit/Adafruit_CAD_Parts) `3777 TT Motor` (MIT). Same yellow body as
ours. Clone motors vary by about ±0.3 mm.

Origin = output shaft axis, centred in the gearbox. Y = shaft axis, Z = up toward the mounting tab, motor can points -Z.

| Feature | Value |
|---|---|
| Gearbox body | 22.3 (X) × 18.6 (Y) × 37.1 (Z, from -25.8 to +11.3) mm |
| Top tab | to Z = +16.0, hole Ø3.0 at Z = +14.0 |
| Mounting holes | 2 × Ø3.0 through Y, at X = ±8.8, Z = -20.6 (17.6 mm apart). Use M3 × 30 bolts. |
| Locating nub | Ø4.0 at X = 0, Z = -11.2, sticks out 1.5 mm on one face (Y = -9.3 → -10.8) |
| Output shaft | Ø5.4 with flats 3.7 mm apart*, both sides, tip at Y = ±18.3 |
| Motor can | Ø19.9 with flats 15 mm apart in Y, ends at Z = -50.6, rear bushing to -54.6 |
| Overall | 22.4 × 36.6 (incl. shafts) × 70.6 mm |
| Electrical | 3-12 V, 95 mA no-load, 29 g |

## Wheel (same set)

| Feature | Value |
|---|---|
| Diameter | 65 mm |
| Width | 30 mm (seller figure)* |
| Hub to gearbox face gap | 4 mm (set when pressing on, clears the M3 heads) |
| Weight | 38 g |

## Battery: JSumo 3S 11.1 V 850 mAh 25C LiPo

Source: Robotus / Robot Sepeti listings (confirmed by the team, 2026-10-16).

| Feature | Value |
|---|---|
| Size | 66 × 24.5 × 19.8 mm* |
| Weight | 71 g |
| Connectors | XT60 discharge lead + JST-XH 4-pin balance lead (leave room for both, plus wire bend radius) |
| Protection | none built in. A separate 3S BMS is required (R-SAF-2) |

## Sensors and electronics (dimensions assumed until the parts arrive)

| Part | Assumed size | Notes |
|---|---|---|
| AS5600 magnetic encoder module (×2) | PCB 23 × 23 × 1.6 mm, chip centred, 4 corner holes ~16 mm square (M3 passes), 7 through-holes: VCC OUT GND / DIR SCL SDA GPO | Chip 1.8 mm from a 6 × 2.5 mm diametric magnet on the wheel; wires soldered flat on the back, 2.5 mm standoffs |
| VS1838B / TSOP38238 IR receiver | Ø7.6 body pocket | Three on the bumper |
| ESP32-S3 N8R2, two USB-C | ~63 × 28 mm, 2 × 22 pins | Sits in female headers on the perfboard, USB toward the rear |
| TB6612FNG module | ~20 × 15 mm | On the perfboard |
| MPU6050 (GY-521) | 21 × 16 mm | On the perfboard |
| Perfboard | 70 × 90 mm, 4 × Ø3 holes on 66 × 86 mm | Layer 3 |
| KCD11 rocker switch | cutout 19.2 × 12.9 mm | Layer-2 rear wall |
