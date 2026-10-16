Reference models of purchased parts, used only to design around. Not printed.

| File | Part | Source | Licence |
|---|---|---|---|
| `tt-motor.step`, `tt-motor.stl` | TT gear motor | [adafruit/Adafruit_CAD_Parts](https://github.com/adafruit/Adafruit_CAD_Parts) `3777 TT Motor` | MIT |
| `esp32s3_wroom1.step` | ESP32-S3-WROOM-1 module (sits on our DevKitC-1 board model) | [espressif/kicad-libraries](https://github.com/espressif/kicad-libraries) | CC-BY-SA 4.0 with design exception |
| `sra_mpu6050.step` | MPU6050 / GY-521 board | [SRA-VJTI/sra-board-hardware-design](https://github.com/SRA-VJTI/sra-board-hardware-design) | MIT |
| `lm2596.step` | LM2596 buck module | [Daxxn/KiCAD-Component-Library](https://github.com/Daxxn/KiCAD-Component-Library) | MIT |
| `kcd11.step` | KCD11 rocker switch | [newell/nixie-clock-esp32c3](https://github.com/newell/nixie-clock-esp32c3) | MIT |
| `vs1838b.step` | VS1838B IR receiver | [RoboticsBrno/RB00-pmod-gadgets](https://github.com/RoboticsBrno/RB00-pmod-gadgets) | MIT |

No licensed model was found for the ESP32-S3-DevKitC-1 board itself, the TB6612FNG module, the LM393 slot sensor, the
3S BMS or the perfboard. `parts_lib.py` builds those from datasheet and seller dimensions (PCB, chips, headers,
connectors). The charger module is still a plain placeholder until it is chosen.
