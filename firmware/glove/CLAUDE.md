# firmware/glove: notes for Claude (local or cloud sessions)

Read README.md here first ("Flashing and checking it runs").

- **Cloud sessions have no USB:** you can edit and build (`pio run`), never flash or read serial. Say so, push the
  change, and leave flashing to a local session or the user.
- Local flash: the glove is `/dev/ttyUSB0`. `platformio.ini` already passes `--no-stub`; do not remove it, the stub
  fails on this board. Build outside `/mnt/localdisk` (ntfs3 kernel bug):
  `PLATFORMIO_BUILD_DIR=$HOME/.cache/cdtp-glove-build pio run -t upload --upload-port /dev/ttyUSB0`.
- Check it booted: open the port with pyserial, pulse reset (`dtr=False; rts=True; sleep 0.1; rts=False`), read
  ~10 s, show only the tail. Expect "MPU6050 hazir!", "Kalibrasyon tamamlandi!" then 1 line/s with `imu ok`.
- `wifi yok` while the robot is off is normal, not a bug.
- The robot is `/dev/ttyACM0` (ESP32-S3, separate firmware in `../robot`). Never ask the user to plug the robot's USB
  in while its battery is on (it can burn the ESP).
- `include/secrets.h` is tracked on purpose (private repo). Never print the password in chat.
- Commits: `<type>(glove): ...`, no AI attribution.
