# Team

The spec's recommended split (spec §3) is below. The advisor may rearrange it, but every module must be covered and the
final report must state each student's concrete contribution, so keep the contribution log current.

## Roles

| Department | Primary responsibility | Folders | Member | Contact |
|------------|------------------------|---------|--------|---------|
| Control & Automation Eng. | Balance, motion, station-approach control | `firmware/robot/` | | |
| Electrical Eng. | Battery, power distribution, protection, charging station power stage, CHG/STAT indicator | `hardware/electrical/`, `firmware/station/` | | |
| Electronics & Communications Eng. | Glove electronics, wireless link, robot-side receiver, signal integrity | `firmware/glove/` (radio), `hardware/electrical/` | | |
| Biomedical Eng. | IMU/EMG selection and placement, calibration, signal processing, five-command mapping, ergonomics | `firmware/glove/` (sensing) | | |
| Computer Eng. | Phone app: telemetry, camera tracking, evaluation, reports | `mobile/` | | |

Mechanical design (`hardware/mechanical/`: chassis, box carrier, charging station) has no listed owner in the spec.
Assigned 2026-10-16: drafted with Claude (AI assistant). The team reviews and owns the result.

**Advisor:** _____

## Interface owners

Each link in [interfaces.md](interfaces.md) has one owner who approves changes.

| Link | Owner |
|------|-------|
| L1 Glove → Robot | |
| L2 Robot → Phone | |
| L3 Station ↔ Robot | |
| L4 Report file | |

## Contribution log

What each person actually built, for the final report. Link PRs/commits where possible.

| Date | Member | Contribution | Link |
|------|--------|--------------|------|
|      |        |              |      |
