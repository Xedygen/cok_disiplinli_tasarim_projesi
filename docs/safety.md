# Safety

Mandatory items from the spec plus the practical rules that keep people and hardware intact. This does not replace
the faculty's lab and occupational health and safety procedures (spec §4.4).

## Mandatory on the robot (gate items, see [test-plan.md](test-plan.md#gate-checks-before-any-scoring))

- [ ] **Emergency stop / main power cutoff** within easy reach on the body, cutting motor power physically (R-SAF-1).
- [ ] **Lithium pack with BMS** (over-charge, over-discharge, over-current, short circuit) (R-SAF-2).
- [ ] **Fuse or electronic current limit** on the main motor line, sized for motor stall current (R-SAF-3).
- [ ] Main supply ≤ 24 V DC (R-PLT-4).

## Wearable

- [ ] EMG/biosignal hardware is battery-powered only and galvanically isolated from mains. **Never** wear the glove
      while it is connected to a USB port on a mains-powered PC or charger (R-SAF-4).
- [ ] No sharp edges or hot parts against the skin; the glove battery is protected and enclosed.

## Charging station

- [ ] Exposed contacts are unpowered or current-limited when the robot is not docked.
- [ ] Reverse-polarity protection on the robot side of the contacts.
- [ ] Station power supply is a certified adapter; no exposed mains wiring.

## Bench rules

- Test balance code with the robot **tethered or held** (or wheels off the ground) until the controller is stable.
  A runaway two-wheeler at full PWM can hurt shins and break itself.
- On fault (tilt past recovery angle, lost IMU), firmware cuts motor output. The physical e-stop is still the backup.
- Charge Li-ion packs only with the matching charger, never unattended, on a non-flammable surface. Swollen or damaged
  cells go out of service.
- Soldering: ventilation, eye protection, iron in its stand.
- If something is hazardous: stop work, make it safe, tell the advisor.
