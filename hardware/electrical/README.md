# Electrical

Schematics, PCBs, battery/BMS, power distribution, protection, charger and the CHG/STAT indicator.

- Requirements: R-PLT-4, R-SAF-1..3, R-C-4/6/7 in [requirements.md](../../docs/requirements.md)
- Decided: D6 JSumo 3S LiPo 850 mAh + separate 3S BMS, D7 pogo pins + pads, D8 charger IC on the robot ([architecture.md](../../docs/architecture.md#open-decisions))

Put KiCad (or other) projects in their own subfolders, e.g. `robot-power/`, `station/`, `glove/`.
Commit exported PDFs of schematics next to the sources so non-EDA users can read them.

- Robot wiring (what connects to what, cable routes): [wiring.md](wiring.md)
