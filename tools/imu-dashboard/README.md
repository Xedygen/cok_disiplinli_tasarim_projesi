# IMU dashboard (PC)

Live tuning page for the robot: tilt/rate/motor charts, centre-of-mass trim, every live parameter, Ke calibration,
"copy as config.h" and the console. Python stdlib only.

```sh
python3 dashboard.py        # then open http://localhost:8000, PC joined to Wi-Fi CDTP-Robot
```

- `dashboard.py` listens on UDP 4210, sends `hi` to `192.168.4.1:4211` every second and forwards commands from the
  page (`POST /cmd`, header `X-Dashboard: 1`). The robot's replies and its 50 Hz `imu` frames reach the page over SSE
  (`/events`). Protocol: L2b in [docs/interfaces.md](../../docs/interfaces.md).
- After 8 s of silence it runs `nmcli con up CDTP-Robot` to rejoin the robot's AP.
- Session logs go to `~/cdtp-logs/` (not `/mnt/localdisk`, see the robot README).
- `index.html` is re-read on every request, so page edits need no restart. UI text is Turkish.
- The phone app's **IMU** tab (`mobile/lib/imu_control.dart`) is a port of this page. The robot streams to the last
  sender only, so run one of them at a time. Keep the two in step when a control is added here.
- Space bar = DURDUR (`kill`).
