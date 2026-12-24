# Mechanical

Chassis, wheel/motor mounts, medication-box carrier, docking contacts and sensor mounts.

- Requirements: R-PLT-1..3, R-E-1/2 in [requirements.md](../../docs/requirements.md)
- Links: docking geometry and contacts in L3, [interfaces.md](../../docs/interfaces.md)
- Part dimensions: [parts.md](parts.md)

| Assembled | Exploded | Wiring (printed parts see-through) |
|---|---|---|
| ![assembled](renders/assembled-iso.png) | ![exploded](renders/exploded-iso.png) | ![wiring](renders/wiring-iso.png) |

More views in [renders/](renders/). What connects to what: [hardware/electrical/wiring.md](../electrical/wiring.md).

## Files

| File | What |
|---|---|
| [build_robot.py](build_robot.py) | Source of truth. Builds the whole robot in FreeCAD. Every dimension is a named constant at the top. |
| [parts_lib.py](parts_lib.py) | Purchased-part models: real STEP models from [ref/](ref/) where licensed, built stand-ins otherwise |
| [wiring.py](wiring.py) | Cable runs, drawn in the model and printed as the wiring table |
| [check_robot.py](check_robot.py) | Clash check, tip angle, centre of mass and fall time constant. Run after the build. |
| [explode_robot.py](explode_robot.py) | Builds the exploded-view document after the build |
| [robot.FCStd](robot.FCStd) | Built model (printed parts `P_*`, purchased parts `R_*` for reference) |
| [printed-parts.step](printed-parts.step), [stl/](stl/) | Exports for printing |

Rebuild: copy the `*.py` files to `~/snap/freecad/common/cdtp/` and `ref/` to `~/snap/freecad/common/cdtp/ref/` (snap
FreeCAD cannot read `/mnt`; `tt-motor.step` also goes in the top folder), then in the FreeCAD Python console run
`exec(open(".../build_robot.py").read())`, then `check_robot.py` and `explode_robot.py` the same way.

## Layout

Bottom to top, all centred over the axle:

1. **Layer 1 frame**: the battery lies on its side between two 13 mm walls. Each TT motor bolts to a wall's outer face. An
   A hex-pattern hood covers each motor (top, front, rear, and the outer side behind the wheel). The disc slots in the
   wall are left over from the old slot encoders and stay empty.
   Encoders: a 6 × 2.5 mm diametric magnet sits in a printed cap glued on the centre of each wheel's outer face. An AS5600
   module faces it 1.8 mm away (datasheet range 0.5-3 mm), screwed by its 4 corner holes (about 16 mm apart, check
   yours) onto 2.5 mm standoffs on a separate sensor plate. The gap behind the module is for the jumper wires
   soldered flat into its holes; they leave upward between the top standoffs. The plate's foot screws onto a beam
   that runs forward from the hood top, in front of the tyre.
2. **Layer 2 power deck**: 3S BMS, 12 V → 5 V buck, charger module. 10 mm M3 grid so module choice stays open. Rocker
   switch in the rear wall, battery leads come up through the rear slot.
3. **Layer 3 logic deck**: a 70 × 90 mm perfboard carrying the ESP32-S3 N8R2, TB6612FNG and MPU6050. The USB-C ports
   face the window in the rear wall.
4. **Layer 4 box top**: tray for the 95 × 50 × 20 mm aspirin box, velcro strap through the side slots.
5. **Front bumper**: three docking pads (+, detect, −), three 38 kHz IR receivers with blinder tubes (centre narrow, sides
   ±35°) and a 5 mm LED hole. The XL4015 charger has no STAT pin, so the hole stays empty (or
   takes a power LED); the charger's own LEDs and display show charging.

Layers 2 and 3 have hex-pattern walls on the sides and rear, printed as part of the deck. The hexagons point up so the
walls print without supports.

Model figures (check_robot.py): body about 400 g plus 76 g of wheels. Centre of mass 42 mm above the axle and 0.3 mm
behind it (lean -0.4°), so the PID does not hold a constant offset. Fall time constant about 98 ms. A non-wheel point
touches the floor only past 17° forward (encoder plates) and 25° backward (motor hoods).

## Printing (Bambu P1S, 0.4 nozzle, PLA Tough, textured PEI)

Ready-to-print plates are in [print/gcode/](print/gcode/). Everything prints in black PLA Tough, so parts are merged
into two plates; copy them to the P1S SD card's `model/` folder. Rebuild after a design change:
FreeCAD `build_robot.py` → `check_robot.py` → `export_stl.py` (print-oriented STLs in [stl/](stl/)) →
`python3 print/slice_robot.py` (run `print/make_profiles.py` first if the presets change).

| Plate | Parts | Time | PLA |
|---|---|---|---|
| cdtp_1_frame_layer2_layer3 | robot: layer-1 frame, power deck, logic deck (everything needed to wire the electronics) | 5.4 h | 156 g |
| cdtp_2_motor_hoods_x2_box_top_front_bumper | robot: both motor hoods, 2 magnet caps, 2 encoder plates, box top, docking bumper (2 plates) | 4.1 h | 134 g |
| cdtp_3_station_panels_x6 | station: base, front, both side walls, back, top (Bambu splits it over 2 plates) | 5.2 h | 158 g |

Settings: 0.20 mm layers, 4 walls, 20 % gyroid, 220 °C nozzle, 55 °C textured PEI. Supports are enabled on every plate
(tree, auto, 40° threshold) and the slicer decides where; clear any support out of the nut slots and screw holes before
assembly.

Print orientation (set in `export_stl.py`): frame tray down, magnet caps pocket up, encoder plates on their outer face, decks and box top deck down,
hoods on their wall-side face, bumper upright; station base, side walls, back and top flat, front panel on its side.

## Charging station

[build_station.py](build_station.py) builds it in the robot's frame (run after `build_robot.py`);
[check_station.py](check_station.py) tilts the docked robot onto the station and reports the fit. Model:
[station.FCStd](station.FCStd), robot docked against it: [docked.FCStd](docked.FCStd).

| Station | Exploded | Robot (docked) |
|---|---|---|
| ![station](renders/station-iso.png) | ![station exploded](renders/station-exploded-iso.png) | ![docked](renders/docked-iso.png) |

`explode_station.py` builds the exploded document ([station-exploded.FCStd](station-exploded.FCStd)) after
`build_station.py`.

- **Contacts:** three pogo pins (Ø3 barrel, 16 mm, 2.5 mm travel) at Z = 100 mm, X = −22 (+V), 0 (detect), +22 (GND),
  matching the bumper pads. Power pins stick out 3.0 mm, detect 2.4 mm, so detect touches last.
- **How it rests:** the robot drives in upright, the pins touch at Y = 56 (power) and 56.6 (detect), the robot leans its
  3° (`DOCK_PUSH_DEG`) and its bumper face comes to rest on the tower face at 2.37°. Pins are then compressed 1.8 mm
  (power) and 1.2 mm (detect) of 2.5, and centred on the pads.
- **IR beacon:** three 5 mm IR LEDs (0°, ±25°) at Z = 146.5, the robot's receiver height, on the set-back upper face.
  Each LED pushes in from the front until its rim seats; the dome ends 0.6 mm proud of the face (receivers 11 mm clear
  when docked, bumper 7.6 mm). Green power LED in the top panel. All drawn in the model (`SR_IRLed_*`, `SR_PowerLed`).
- **Size:** tower 80 × 46 × 165 mm (X × Y × Z) on a 112 × 46 mm base; about 158 g of PLA, the old tower with funnel
  arms took about 350 g.
- **No funnel:** the robot lines up on the IR beacon alone. Lateral tolerance is the pad width: ±7 mm at the pins.
  The station must not slide when the robot pushes, so screw the base to the floor (4 × Ø4.5 holes) or use
  double-sided tape.
- **Panels:** base, front (contact face, pin block, LED block), two side walls, back and top, printed separately with
  hexagon cut-outs in the walls and base. 10 × 8 mm rails on the inside of the front and back panels take M3
  self-tapping screws (2.7 mm pilots): 5 through each side wall, 4 down through the top, 4 up through the base
  (counterbored). 18 × M3 × 10 self-tapping in total.
- **Inside:** the 50 × 70 perfboard stands upright on four standoffs on the back panel, so the board comes out with it.
  DC jack (`SR_DCJack`, 5.5/2.1 panel mount, Ø8 hole) in the right side wall at Y 86, Z 90, above the board and
  behind the pin block.
- Pogo pin size is a placeholder until bought: change `POGO_*` in `build_station.py` and rebuild.
- The robot's IR/LED wires now run under the IR head and down a groove in the bumper face, so nothing sticks out where
  the bumper rests on the tower.

## Hardware

| Qty | Part | Where |
|---|---|---|
| 4 | M3 × 30 socket head | motors: through the gearbox into the layer-1 wall, head on the wheel side |
| 8 | M3 × 8 self-tapping | AS5600 module → encoder plate standoffs (4 per side, heads on the magnet side) |
| 4 | M3 × 10 self-tapping | encoder plate foot → hood beam (2 per side, slotted: slide the plate to set the gap) |
| 4 | M3 × 12 | perfboard → layer-3 bosses |
| 18 | M3 × 10 | layer 2 → layer 1 (4), layer 3 → layer-2 posts (4), layer 4 → layer-3 posts (4, heads sit flush), bumper (2), motor hoods (4) |
| 32 | M3 hex nut | every screw above. Nuts slide into side slots or drop into hex pockets |
| 1 | 20 mm velcro strap, ~25 cm | over the aspirin box |
| 1 | 2-3 mm foam pad | on top of the battery, under layer 2 |
| 3 | copper tape or nickel strip, 14 × 20 mm | docking pads on the bumper |

Assembly order:

1. Layer 1: bolt each motor to its wall. Press the wheel on, then glue the magnet cap centred on the wheel's outer face
   (magnet in its pocket).
2. Motor hoods: lower each from above (the beam passes in front of the tyre) and screw it to the wall (2.5 mm hex key).
3. Encoder plates: solder the 4 wires flat into the module's VCC, GND, SDA and SCL holes (plus DIR to GND), screw the
   module onto the plate, chip toward the magnet, then screw the plate's foot onto the beam end. Slide it in the slots
   until the chip is about 2 mm from the magnet. To take a wheel off later: remove the 2 foot screws and lift the
   plate away with the module still on it.
4. Battery → layer 2 (screws from the top) → layer 3 (wire it first) → layer 4 → bumper.

Insert each nut into its slot before the part above covers it.

Press each wheel on leaving a 4 mm gap to the gearbox face so it clears the screw heads (wheel centres 122 mm apart).
