# tools/imu-dashboard: notes for Claude / AI agents

Read README.md here first. Rules that are not obvious from the code:

- **Never ask the user to plug in USB while the robot's battery is on** (burns the ESP32). Flash only with battery off.
- Our robot's Wi-Fi is `CDTP-Robot`. `CDTP-ROBOT` (capitals) belongs to another group: never join or command it.
  Join: `nmcli -w 20 con up id CDTP-Robot`.
- Start the server as a background task (`python3 -I dashboard.py` in this folder); check whether one is already
  running before starting another, and stop only the one you started.
- Talk to the robot through the running server, not a second UDP client (the robot streams to the last sender only):
  `curl -s -X POST -H "X-Dashboard: 1" --data "<cmd>" http://localhost:8000/cmd`, read replies with
  `timeout 4 curl -sN http://localhost:8000/events | grep -m3 ...`. Never dump the raw stream: it is 50 lines/s.
- Logs for post-mortems: `~/cdtp-logs/robot-YYYYMMDD.jsonl`. `grep`/`tail` them, don't read them whole.
- Write logs and builds under `~/`, never `/mnt/localdisk` (ntfs3 kernel bug).
- Firmware commands: `help` on the robot console, source in `firmware/robot/src/console.cpp`.
- Changes to this page that need new robot data also need a firmware flash; keep new fields optional in `index.html`.
