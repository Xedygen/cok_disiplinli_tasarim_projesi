# IMU dashboard (PC)

Live tuning page for the robot: tilt/rate/motor/IR charts, centre-of-mass trim, every live parameter, Ke calibration,
"copy as config.h" and the console. Python stdlib only, nothing to install.

## Using it (people)

1. **Robot power.** Battery on, USB cable out. Never have USB plugged in while the 5 V battery supply is on: it can
   burn the ESP32. USB only for flashing, with the battery off.
2. **Join the robot's Wi-Fi** `CDTP-Robot` (not `CDTP-ROBOT`, that is another group's robot). The robot is `192.168.4.1`.
   First time on a Linux PC: `./setup.sh` saves the Wi-Fi profile (password from
   `firmware/robot/include/secrets.h`) and makes `~/cdtp-logs`. Then `nmcli -w 20 con up id CDTP-Robot`.
   Other systems: join `CDTP-Robot` by hand with the `AP_PASSWORD` from that file.
3. **Start the server** from this folder:
   ```sh
   python3 dashboard.py            # PC only: open http://localhost:8000
   python3 dashboard.py --join     # also rejoin CDTP-Robot whenever the robot goes quiet for 8 s (nmcli)
   python3 dashboard.py --lan      # also reachable from a phone on the same Wi-Fi, open the printed address
   ```
4. **Open http://localhost:8000.** The charts move within a second if the link is up.

On the page:

| Control | What it does |
|---|---|
| **DURDUR** / space bar | Motors off at once (`kill`, bench mode). Use it before you pick the robot up. |
| **Dengeyi başlat** | Leaves bench mode and starts balancing (`exit`). Hold the robot upright first. |
| **Gyro kalibre et** | Re-measures the gyro bias (`cal`). DURDUR first, robot still on the table. |
| **Şu anki açıyı al** | Takes the current tilt as the balance point (centre-of-mass trim). |
| Parameter sliders | Live gains (`set <name> <value>`), lost on reboot. **config.h satırları** copies them as code to keep. |
| **Sol/Sağ 10 s çevir** | Ke (back-EMF) calibration per motor, then **Ke'yi robota gönder**. Wheels in the air. |
| IR chart, "IR sol/orta/sağ" | Edges per window from each dock IR receiver; ● = above the "seen" threshold. |
| Console | Any robot console command; type `help` for the list. |

Session logs: every packet and command goes to `~/cdtp-logs/robot-YYYYMMDD.jsonl`, one JSON object per line
(`pc_t` = PC time). Send that file when reporting a problem.

Troubleshooting:
- **Page loads, no data:** PC is not on CDTP-Robot (it falls back to other networks on its own), or the phone app's
  IMU tab is running: the robot streams to the last sender only, so use one at a time.
- **`ok:0` / IMU LOST:** reboot the robot; report it if it comes back.
- **IR chart empty:** the firmware on the robot predates the IR fields (commit adeeeba, 2026-12-25).

## How it works (developers)

- `dashboard.py` listens on UDP 4210 (also gets the 5 Hz telemetry broadcast), sends `hi` to `192.168.4.1:4211`
  every second so the robot keeps streaming its 50 Hz `imu` frames here, and forwards commands from the page
  (`POST /cmd`, header `X-Dashboard: 1`, max 90 bytes). Robot replies and frames reach the page over SSE (`/events`).
  Protocol: L2b in [docs/interfaces.md](../../docs/interfaces.md).
- Logs go to `~/cdtp-logs/`, not `/mnt/localdisk` (its ntfs3 driver has crashed on heavy writes).
- `index.html` is re-read on every request, so page edits need no restart. UI text is Turkish.
- New field on the page = add it to `stream_dashboard()` in `firmware/robot/src/console.cpp` (watch the buffer
  size), read it in `onImu` in `index.html` behind an `if (d.field)` so older firmware still works, and list it in
  docs/interfaces.md.
- The phone app's **IMU** tab (`mobile/lib/imu_control.dart`) is a port of this page. Keep the two in step when a
  control is added here.

From a shell, without the browser:
```sh
curl -s -X POST -H "X-Dashboard: 1" --data "status" http://localhost:8000/cmd   # send a command
curl -sN http://localhost:8000/events                                           # live stream; replies come as {"reply":...}
```
