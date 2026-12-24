# Two-Wheeled Indoor Patient Assistance Robot

YTÜ EEF Multidisciplinary Design Project (ÇDTP), 2026-2027 Fall.

A self-balancing two-wheeled robot carries a closed medication box to a target point, driven by commands from a
wearable glove. At the end of the task it docks itself at a charging station and charging starts with no human help.
A phone app watches the run through its own camera, shows live telemetry and writes a pass/fail report that cannot be
edited afterwards.

The official spec is in [docs/spec/](docs/spec/) (`spec-v14-en.pdf`, `spec-v14-tr.pdf`). If this repo and the spec
disagree, the spec wins.

## Modules

| Code | Module                      | Lives in                                         | Rubric |
|------|-----------------------------|--------------------------------------------------|--------|
| A    | Balancing robot             | [firmware/robot/](firmware/robot/), [hardware/](hardware/) | C1     |
| B    | Wearable command glove      | [firmware/glove/](firmware/glove/)               | C2     |
| C    | Automatic charging station  | [firmware/station/](firmware/station/), [hardware/electrical/](hardware/electrical/) | C3     |
| D    | Mobile monitoring app       | [mobile/](mobile/)                               | C4     |
| E    | Medication-box transport    | [hardware/mechanical/](hardware/mechanical/)     | C5     |

## Repository layout

```
docs/
  spec/              official spec + intro slides (read-only, do not edit)
  requirements.md    every "must" from the spec, with an ID, owner and rubric link
  architecture.md    system diagram, component split, open decisions
  interfaces.md      contracts between modules: glove→robot, robot→phone, station↔robot
  test-plan.md       final-test protocol as runnable checklists (C1-C5)
  safety.md          mandatory safety items and lab rules
  budget.md          bill of materials and spend tracking
  schedule.md        semester plan and milestones
  team.md            who owns what; individual contributions for the report
firmware/
  robot/             balance control, motion, docking, telemetry (Module A, C, E)
  glove/             IMU/EMG sensing and command classification (Module B)
  station/           IR beacon and anything the dock needs (Module C)
mobile/              phone app: telemetry, camera tracking, evaluation, report, IMU control tab (Module D)
tools/
  imu-dashboard/     PC tuning page: live IMU charts, parameters, console over UDP (see its README)
hardware/
  electrical/        schematics, PCBs, power and charging design
  mechanical/        CAD, chassis, wheel mounts, box carrier, dock geometry
```

Each module folder has its own README with its scope, its requirements and its open decisions.

## Where to look first (current state, 2026-12)

- **Balancing and tuning:** [firmware/robot/README.md](firmware/robot/README.md) ("Tuning and the UDP console"). The live
  tuning parameters and their ranges are the `PARAMS` table in `firmware/robot/src/console.cpp`. Defaults are in
  `firmware/robot/include/config.h`.
- **Tuning from a PC:** [tools/imu-dashboard/](tools/imu-dashboard/). **From the phone:** the app's **IMU** tab
  (`mobile/lib/imu_control.dart`). Both use the same UDP command port. Use only one at a time.
- **Known hardware fault:** brownouts and silent hangs on battery under motor load. See
  [firmware/robot/README.md](firmware/robot/README.md) ("Known issues") before debugging "no connection" on battery.
- **Wire contracts** (telemetry, command port, glove, dock): [docs/interfaces.md](docs/interfaces.md).
- **Robot power handoff to the BMS:** [docs/bms-handoff.md](docs/bms-handoff.md).

## Working rules

- Anything that crosses a module boundary (message formats, IR codes, connector pinouts) goes in
  [docs/interfaces.md](docs/interfaces.md) **before** code is written against it. Change it there first, then tell
  the other owners.
- Commit format: `<type>(<scope>): <description>`, e.g. `feat(robot): add complementary filter`. Types: feat, fix,
  refactor, docs, test, chore, perf, ci. Scopes: robot, glove, station, mobile, hw, docs, tools.
- Work on a branch, merge to `main` through a pull request reviewed by at least one other member.
- Tag the exact commit used in the final evaluation (`final-eval`). The spec bans firmware/parameter changes after the
  evaluation starts ([R-INT-1](docs/requirements.md)).
- Never commit secrets, Wi-Fi passwords or API keys. Put them in an untracked `.env` or `secrets.h` and commit an example
  file instead.
