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
   encoder disc sits on each motor's inner shaft inside a pocket in the wall, and the LM393 slot sensor hangs under it.
   A hex-pattern hood covers each motor (top, front, rear, and the outer side behind the wheel).
2. **Layer 2 power deck**: 3S BMS, 12 V → 5 V buck, charger module. 10 mm M3 grid so module choice stays open. Rocker
   switch in the rear wall, battery leads come up through the rear slot.
3. **Layer 3 logic deck**: a 70 × 90 mm perfboard carrying the ESP32-S3 N8R2, TB6612FNG and MPU6050. The USB-C ports
   face the window in the rear wall.
4. **Layer 4 box top**: tray for the 95 × 50 × 20 mm aspirin box, velcro strap through the side slots.
5. **Front bumper**: three docking pads (+, detect, −), three 38 kHz IR receivers with blinder tubes (centre narrow, sides
   ±35°) and the charge LED.

Layers 2 and 3 have hex-pattern walls on the sides and rear, printed as part of the deck. The hexagons point up so the
walls print without supports.

Model figures (check_robot.py): body about 400 g plus 76 g of wheels. Centre of mass 42 mm above the axle and 0.3 mm
behind it (lean -0.4°), so the PID does not hold a constant offset. Fall time constant about 98 ms. A non-wheel point
touches the floor only past 17° forward (encoder sensor boards) and 25° backward (motor hoods).

## Printing (Bambu P1S, PLA Tough, 0.2 mm, 3 walls, 20 % gyroid)

| STL | Qty | Orientation | Supports |
|---|---|---|---|
| layer1-frame | 1 | tray side down | none |
| encoder-disc | 2 | flat, hub up | none |
| encoder-spacer | 2 | upright | none |
| motor-hood-right, motor-hood-left | 1 each | top plate down | none |
| layer2-power-deck | 1 | deck down, walls up | none |
| layer3-logic-deck | 1 | deck down, walls up | none |
| layer4-box-top | 1 | deck down | none |
| front-bumper | 1 | upright, as modelled | yes, under the rear flange only |

Print the encoder discs in black or paint them matte black, otherwise the slot sensor may see through them.

## Hardware

| Qty | Part | Where |
|---|---|---|
| 4 | M3 × 30 socket head | motors: through the gearbox into the layer-1 wall, head on the wheel side |
| 2 | M3 × 16 | encoder sensor PCB → spacer → layer-1 wall |
| 4 | M3 × 12 | perfboard → layer-3 bosses |
| 18 | M3 × 10 | layer 2 → layer 1 (4), layer 3 → layer-2 posts (4), layer 4 → layer-3 posts (4, heads sit flush), bumper (2), motor hoods (4) |
| 32 | M3 hex nut | every screw above. Nuts slide into side slots or drop into hex pockets |
| 1 | 20 mm velcro strap, ~25 cm | over the aspirin box |
| 1 | 2-3 mm foam pad | on top of the battery, under layer 2 |
| 3 | copper tape or nickel strip, 14 × 20 mm | docking pads on the bumper |

Assembly order: motors and encoders on layer 1 → motor hoods → battery → layer 2 (screws from the top) → layer 3 (wire it first) →
layer 4 → bumper. Insert each nut into its slot before the part above covers it.

Press each wheel on leaving a 4 mm gap to the gearbox face so it clears the screw heads (wheel centres 122 mm apart).
