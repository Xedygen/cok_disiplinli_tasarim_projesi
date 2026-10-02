# Test Plan

The final evaluation as checklists (spec §7, §8). Every subtest is **pass = 5, fail = 0**, with no partial credit.
Run the full set in rehearsal (weeks 12-13) and log every run in [Rehearsal log](#rehearsal-log).

## Common conditions (apply to every subtest)

- [ ] Flat, hard, dry, level indoor floor.
- [ ] Medication box on the robot. Box falls = subtest fails (R-E-1).
- [ ] Only the two main wheels touch the floor (R-PLT-1).
- [ ] Nobody touches the robot. Touch-induced balance loss = fail (R-A-6).
- [ ] Glove commands: physical response starts within 2 s (R-B-4).
- [ ] Jury stopwatch is the time reference; the app measures distance.
- [ ] Firmware tagged `final-eval` is flashed; nothing changes after the evaluation starts (R-INT-1).

## Gate checks (before any scoring)

| Check | Pass condition | Req |
|-------|----------------|-----|
| Passive stability, +10° | motors off, released from +10°: does **not** return upright within 5 s | R-PLT-3 |
| Passive stability, -10° | same from -10° | R-PLT-3 |
| Emergency stop | reachable, cuts motor power | R-SAF-1 |
| Battery | BMS-protected pack, ≤ 24 V | R-SAF-2, R-PLT-4 |
| Motor-line protection | fuse or electronic limit present | R-SAF-3 |

## C1: Balance and basic motion (20)

| # | Test | Pass condition | Req |
|---|------|----------------|-----|
| 1 | Static balance | 30 s balanced in place | R-A-1 |
| 2 | Forward | about 1 m forward, then still for 3 s | R-A-2 |
| 3 | Backward | about 1 m back, then still for 3 s | R-A-3 |
| 4 | Recovery | recovers within 10 s from about +10° **and** about -10° | R-A-4 |

## C2: Glove commands (20)

Every command comes wirelessly from the glove only. Robot responds within 2 s and stays balanced. STOP follows each
motion command and is scored together with it.

| # | Test | Pass condition | Req |
|---|------|----------------|-----|
| 1 | Forward + stop | about 0.5 m forward, stops | R-B-1..4 |
| 2 | Backward + stop | about 0.5 m back, stops | R-B-1..4 |
| 3 | Left + stop | about 90° left, stops | R-B-1..4 |
| 4 | Right + stop | about 90° right, stops | R-B-1..4 |

## C3: Automatic charging station (20)

Robot starts inside the 30 cm / 90° approach region. No human or glove input from then on.

| # | Test | Pass condition | Req |
|---|------|----------------|-----|
| 1 | Detect | finds the station by IR and heads toward it unaided | R-C-2 |
| 2 | Dock | adjusts heading and speed, docks, motors stop | R-C-3, R-C-5 |
| 3 | Charge start | charging starts within 5 s; hardware indicator turns on | R-C-4, R-C-6 |
| 4 | Indicator follows | pulled away: off within 2 s. Put back: on within 5 s | R-C-7 |

## C4: Mobile visual measurement (20)

| # | Test | Pass condition | Req |
|---|------|----------------|-----|
| 1 | Telemetry | wireless link up; charging + tilt shown live at 1 Hz | R-D-1, R-D-2 |
| 2 | Camera tracking | robot motion and direction detected from the camera and shown live | R-D-5 |
| 3 | Auto evaluation | app decides pass/fail for the selected task by itself | R-D-3, R-D-8 |
| 4 | Report | each test produces a report with video or timestamped record; result can't be changed to "pass" afterwards | R-D-9 |

## C5: Integrated task and repeatability (20)

The same task 4 times, independently. Each full run = 5 points.

Sequence per run:

1. [ ] Robot starts balanced with the box, waits 5 s.
2. [ ] Driven by glove to the target point (about 1 m, with a direction change).
3. [ ] Waits 5 s at the target without dropping the box.
4. [ ] Heads to the station; enters the approach region; docks autonomously.
5. [ ] Charging starts with no human intervention.
6. [ ] App writes the result record.

| Run | Pass/Fail | Notes |
|-----|-----------|-------|
| 1   |           |       |
| 2   |           |       |
| 3   |           |       |
| 4   |           |       |

## Evaluation record form (spec §8.1)

| Criterion            | S1  | S2  | S3  | S4  | Total |
|----------------------|-----|-----|-----|-----|-------|
| C1 Balance & motion  | /5  | /5  | /5  | /5  | /20   |
| C2 Glove             | /5  | /5  | /5  | /5  | /20   |
| C3 Auto charging     | /5  | /5  | /5  | /5  | /20   |
| C4 Mobile app        | /5  | /5  | /5  | /5  | /20   |
| C5 Integrated task   | /5  | /5  | /5  | /5  | /20   |
| **Overall**          |     |     |     |     | /100  |

## Rehearsal log

One line per full rehearsal. Note the commit hash so results tie to code.

| Date | Commit | C1 | C2 | C3 | C4 | C5 | Total | Failures / notes |
|------|--------|----|----|----|----|----|-------|------------------|
|      |        |    |    |    |    |    |       |                  |
