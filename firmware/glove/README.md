# Glove firmware (Module B)

IMU sensing, per-user calibration, five-command classification, wireless send.

- Requirements: R-B-1..5, R-SAF-4 in [requirements.md](../../docs/requirements.md)
- Link: sends L1 in [interfaces.md](../../docs/interfaces.md)
- Decided: D2 ESP-NOW, D4 IMU only ([architecture.md](../../docs/architecture.md#open-decisions))

Calibration values are frozen before the final test. Never wear the glove while it is USB-connected to a mains device.

## Flashing and checking it runs

Glove board: classic ESP32 (ESP32-D0WD-V3, CP2102 USB-UART), shows up as `/dev/ttyUSB0` on Linux (`COMx` on Windows).

```sh
pio run -t upload          # build + flash
pio device monitor         # serial log, 115200
```

- **`A fatal error occurred: Failed to start stub`** (and esptool reporting an odd crystal, e.g. 15.67 MHz): this
  board can't run esptool's RAM stub. `platformio.ini` sets `upload_flags = --no-stub`, so the ROM loader writes the
  flash instead (about 1 min for the whole image). This was why other PCs could not flash it (fixed 2026-12-25).
  By hand: `esptool.py --chip esp32 --port /dev/ttyUSB0 --baud 115200 --no-stub write_flash ...`.
- **Stuck at `Connecting.....`:** hold BOOT, tap EN, release BOOT when the dots start.
- Without PlatformIO: Arduino IDE, board "ESP32 Dev Module", Upload Speed 115200, lib Adafruit MPU6050. The Arduino
  IDE has no no-stub option, so use PlatformIO on boards that show the stub error.

A healthy boot on the serial monitor:
```
glove: reset reason 1, brownout resets so far 0
MPU6050 hazir! Glove MAC 68:09:47:9C:02:A0, robot kanal 1
Eldiveni NOTR pozisyonda sabit tut.          <- hold the hand still in neutral
Kalibrasyon tamamlandi! Referans Roll: ...  Pitch: ...
Roll: ... | KOMUT: DUR | seq 0 | wifi 192.168.4.x | tx ok N fail 0 | rejoin 0 | imu ok
```
- `wifi yok` and a rising `tx ... fail` = the robot is off or out of range. The glove joins the robot's `CDTP-Robot`
  AP to follow its channel (password in `include/secrets.h`), then sends over ESP-NOW to the MAC in
  `include/robot_mac.h`. Rejoins by itself (`rejoin` counts them).
- `MPU6050 bulunamadi!` repeating = IMU wiring (SDA 21, SCL 22, 3V3, GND).
- `KOMUT` changes to ILERI GIT / GERI GIT / SOLA GIT / SAGA GIT when the hand tilts past the thresholds in `src/main.cpp`; the robot only acts
  on it while balancing.
