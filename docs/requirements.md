# Requirements

Every binding requirement in spec v14, with a stable ID. Reference these IDs in issues, commits and test records.
Section numbers point to `spec/spec-v14-en.pdf`.

**Owner** is the module folder responsible. **Rubric** is the scored subtest it feeds (see [test-plan.md](test-plan.md)).

## Platform and fairness (spec §4.1)

| ID       | Requirement | Owner | Rubric |
|----------|-------------|-------|--------|
| R-PLT-1  | In scored tests the robot touches the floor only with its two coaxial main wheels. No third wheel, foot or support. | hw | all |
| R-PLT-2  | Balance is achieved by driving the two main wheels. Unpowered, the robot must not stay upright or self-right. | hw, robot | pretest |
| R-PLT-3  | Passive-stability pretest: motors off, released from +10° and from -10°, robot must **not** return upright within 5 s. Failing this voids "actively balanced". | hw | pretest |
| R-PLT-4  | Runs on its own battery during scored tests. Main supply ≤ 24 V DC. | electrical | all |
| R-PLT-5  | A complete ready-made balancing robot or kit may not be the main platform. General-purpose boards, sensors, drivers, motors, charging modules and mechanical parts are allowed. | hw | all |
| R-INT-1  | After the final evaluation starts: no changes to firmware, control parameters, mechanics or wiring. Only restart and same-type battery swap/charge. | all | all |

## Safety (spec §4.1, §4.4, §5.1)

| ID       | Requirement | Owner | Rubric |
|----------|-------------|-------|--------|
| R-SAF-1  | Physically accessible motor stop / main power cutoff on the robot. | electrical | gate |
| R-SAF-2  | Lithium batteries only as a protected pack with a BMS. | electrical | gate |
| R-SAF-3  | Fuse or electronic current limit in the main motor line. | electrical | gate |
| R-SAF-4  | Biosignal measurement (EMG) only with battery-powered setups galvanically isolated from the mains. | glove | gate |

Details in [safety.md](safety.md).

## Module A: balancing robot (spec §2, §8 C1)

| ID      | Requirement | Owner | Rubric |
|---------|-------------|-------|--------|
| R-A-1   | Stays balanced in place for 30 s. | robot | C1.1 |
| R-A-2   | Moves about 1 m forward, then holds still for 3 s. | robot | C1.2 |
| R-A-3   | Moves about 1 m backward, then holds still for 3 s. | robot | C1.3 |
| R-A-4   | Recovers within 10 s from about +10° **and** from about -10° initial tilt. Both must pass. | robot | C1.4 |
| R-A-5   | All of the above while carrying the medication box. | robot, mech | C1 |
| R-A-6   | Loss of balance from a person touching the robot, or any non-wheel floor contact, fails the subtest. | robot | all |

## Module B: wearable glove (spec §5.1, §8 C2)

| ID      | Requirement | Owner | Rubric |
|---------|-------------|-------|--------|
| R-B-1   | Generates five commands from hand/arm movement or muscle activity: forward, backward, turn left, turn right, stop. | glove | C2 |
| R-B-2   | Commands reach the robot wirelessly. No buttons on the robot, no manual commands from the phone during acceptance. | glove | C2 |
| R-B-3   | Forward/backward: robot moves about 0.5 m. Turn: about 90°. Stop is tested after the motion commands and has no separate score. | robot | C2.1-C2.4 |
| R-B-4   | Physical response starts within 2 s of the command; robot stays balanced. | glove, robot | C2 |
| R-B-5   | Per-user calibration is allowed. Thresholds/algorithm are frozen before the final test. | glove | C2 |

## Module C: automatic charging station (spec §4.3, §8 C3)

| ID      | Requirement | Owner | Rubric |
|---------|-------------|-------|--------|
| R-C-1   | Station is fixed. Robot is placed inside the approach region: 30 cm radius around the station, within a 90° sector. | station | C3 |
| R-C-2   | From there, with no human or glove guidance, the robot detects the station **using an IR transmitter-receiver sensor** and heads toward it. | robot, station | C3.1 |
| R-C-3   | Robot adjusts its own heading and speed, aligns and docks. Lifting or pushing it in is forbidden. | robot | C3.2 |
| R-C-4   | Charging starts within 5 s of correct docking, with no cable, switch or manual placement. Energy transfer: contact pads, spring contacts or inductive. | electrical | C3.3 |
| R-C-5   | Once docked and stable, motors stop. The robot may rest against the dock or be held mechanically/magnetically. | robot | C3.2 |
| R-C-6   | Visible charging indicator on robot or station, driven by the charger IC's CHG/STAT (or equivalent hardware) signal. **Software may not drive it.** | electrical | C3.3 |
| R-C-7   | Robot pulled away (by hand or glove): indicator off within 2 s. Put back: on again within 5 s. | electrical | C3.4 |

## Module D: mobile app (spec §5.2, §8 C4)

| ID      | Requirement | Owner | Rubric |
|---------|-------------|-------|--------|
| R-D-1   | Phone sits in a fixed position seeing the motion area. User confirms the wireless link to the robot in the app. | mobile | C4.1 |
| R-D-2   | App receives charging status and tilt angle from the robot at 1 Hz and shows them live. Link gap must never exceed 2 s while running. | mobile, robot | C4.1 |
| R-D-3   | User picks the task: Static Balance, Robot Guidance, Charging, Integrated Task. | mobile | C4.3 |
| R-D-4   | "Start Test" sets the start timestamp and starts camera recording. A timer shows elapsed time. | mobile | C4.3 |
| R-D-5   | Camera tracks robot position and motion. Live display of motion state (moving, turning, static balance, recovery) and direction (forward, backward, left, right). | mobile | C4.2 |
| R-D-6   | Charging status is judged from camera (position relative to station), robot tilt (docked posture) and battery-level data. | mobile | C4.3 |
| R-D-7   | Test ends by "End Test" or an automatically detected completion condition. | mobile | C4.3 |
| R-D-8   | App decides pass/fail automatically from duration (±2 s), distance (0.8-1.2 m), direction, final position and load condition. | mobile | C4.3 |
| R-D-9   | Result is stored with video or timestamped record, measured values and the decision, in a form that cannot be manually altered afterwards. | mobile | C4.4 |

Task success metrics from spec §5.2:

| Task            | Module | Pass when |
|-----------------|--------|-----------|
| Static Balance  | A      | balanced 30 s |
| Robot Guidance  | B      | correct direction, 0.8-1.2 m travelled |
| Charging        | C      | charging start detected within 5 s |
| Integrated Task | E      | medication box delivered |

## Module E: medication-box transport (spec §4.1, §5.3, §8 C5)

| ID      | Requirement | Owner | Rubric |
|---------|-------------|-------|--------|
| R-E-1   | Carries one closed, dry, unbreakable, spill-proof medication box (e.g. aspirin) in **every** test. Box falls = that subtest fails. | mech | all |
| R-E-2   | Box stays secure during the task but is not permanently mounted to the body. | mech | all |
| R-E-3   | Integrated task, done 4 independent times: start with box → glove-driven to target → wait 5 s without dropping → head to station → charging starts unaided → app writes the record. | all | C5.1-C5.4 |

## Open questions for the advisors

Track answers here with date and who answered.

1. **Guidance distance.** C2 says forward/backward commands move about **0.5 m**, but the app's Robot Guidance task
   passes at **0.8-1.2 m**. Which one does the app check, or does Robot Guidance chain two commands?
2. **"Approximately" tolerances.** Only the app's distance window (0.8-1.2 m) and duration (±2 s) are numeric. What
   tolerance does the jury apply to "about 90°" and "about 1 m" in C1/C2?
3. **Approach region.** Is the 90° sector centred on the station's facing direction? Is 30 cm measured from the dock
   contacts or the station centre?
4. **Glove-to-station leg in C5.** Does "heads toward the charging station" mean the operator drives the robot into the
   approach region with the glove and the robot docks itself from there (as in §4.3)?
5. **Load condition in the app.** How is "condition of the transported item" expected to be measured: from the camera
   only, or may the robot report a box-present sensor?
