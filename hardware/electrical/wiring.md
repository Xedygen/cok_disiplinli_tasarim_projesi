# Robot wiring

What connects to what on the robot. The table is generated from
[hardware/mechanical/wiring.py](../mechanical/wiring.py), the same data that draws the cables in the 3D model, so
update it there and regenerate with `python3 hardware/mechanical/wiring.py`. Pin numbers match
[firmware/robot/include/config.h](../../firmware/robot/include/config.h).

![wiring](../mechanical/renders/wiring-iso.png)

Colour code: red = battery / 12.6 V, black = ground and motor pairs, orange = 5 V, yellow = digital signals,
green = encoders, blue = I2C, white = balance lead, purple = IR receivers.

| Cable | Colour | From | To | Signal |
|---|---|---|---|---|
| battery_main | red | Battery XT60 | BMS B+ / B- | 12.6 V pack, 18 AWG pair |
| battery_balance | white | Battery balance lead (JST-XH 4) | BMS B-, B1, B2, B+ | cell taps |
| bms_to_switch | red | BMS P+ | KCD11 rocker | switched supply, 18 AWG |
| switch_to_buck | red | KCD11 rocker | LM2596 IN+ and TB6612 VM | 12.6 V bus |
| vm_to_driver | red | 12.6 V bus | TB6612 VM | motor supply, 22 AWG |
| buck_5v | orange | LM2596 OUT (set to 5.0 V) | ESP32-S3 5V pin | 5 V logic supply |
| motor_left | black | Left TT motor | TB6612 A01 / A02 | motor pair |
| motor_right | black | Right TT motor | TB6612 B01 / B02 | motor pair |
| encoder_left | green | Left slot sensor (VCC, GND, DO) | not fitted (GPIO10 is now EMF BO2) | encoder |
| encoder_right | green | Right slot sensor (VCC, GND, DO) | ESP32 3V3, GND, GPIO11 | encoder |
| dock_plus | red | Bumper pad +V (left) | Charger IN+ (through Schottky) | station DC |
| dock_gnd | black | Bumper pad GND (right) | Charger IN- | station GND |
| dock_detect | yellow | Bumper pad detect (centre) | ESP32 GPIO21 (pull-up) | low = docked |
| charger_out | red | Charger OUT | BMS P+ / P- | 12.6 V CC/CV charge |
| back_emf | white | 4 x divider: TB6612 AO1/AO2/BO1/BO2 ─47k─► pin ─10k─► GND | ESP32 GPIO2, GPIO3, GPIO7, GPIO10 | wheel speed from back-EMF |
| ir_receivers | purple | 3 x VS1838B (VCC, GND, OUT) | ESP32 3V3, GND, GPIO12/13/14 | 38 kHz beacon |
| charge_led | red | Charge LED (5 mm) | Charger STAT (hardware, R-C-6) | indicator |
| i2c_mpu | blue | MPU6050 VCC, GND, SDA, SCL | ESP32 3V3, GND, GPIO8, GPIO9 | I2C |
| driver_ctrl | yellow | TB6612 PWMA AIN1 AIN2 PWMB BIN1 BIN2 STBY VCC | ESP32 GPIO4/5/6, PWMB GPIO18, 15/16/17, 3V3 | motor control |
| vbat_sense | orange | 12.6 V bus (100k/22k divider) | ESP32 GPIO1 | battery voltage |

## Power path

```
Battery 3S ──XT60──► BMS (B+/B-, balance B1/B2) ──P+──► KCD11 switch ──► 12.6 V bus ─┬─► TB6612 VM
                                  ▲                                                   ├─► LM2596 ─5 V─► ESP32-S3 5V
Dock pads +/- ──Schottky──► charger module ──12.6 V CC/CV──► BMS P+/P-               └─► 100k/22k ─► GPIO1
ESP32 3V3 ──► MPU6050, TB6612 VCC, slot sensors, IR receivers
```

## Cable routing

- Battery leads leave the bay over the rear lip and come up through the rear slot in layer 2.
- Motor pairs leave each hood through the slot in its top, run forward in the gap under layer 2, rise through the
  side slots in layer 2, then through the rear pass in layer 3 to the TB6612.
- Encoder leads rise in front of the motor hoods and come up through the front slots in layers 2 and 3.
- Dock pad wires go through the bumper plate at pad height and down through the front slots to the charger.
- IR receiver and LED wires drop out of the bumper head and enter layer 3 through the hole in the bumper plate.
- On the perfboard, wire everything on the underside. Leave the ESP32 USB ports clear for the rear window.

## Open

- Charger module not chosen (placeholder in the model). It must charge 3S Li-ion/LiPo at 12.6 V and expose a STAT
  output (R-C-6).
- Add a Schottky diode on the dock + input (polarity protection, L3) and a fuse after the BMS.
