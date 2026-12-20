"""ÇDTP charging station: a thin tower with pogo-pin contacts and an IR beacon, printed as flat panels and screwed
together. No floor funnel: the robot lines up on the IR beacon, and the base is screwed or taped to the floor.

Run inside FreeCAD after build_robot.py (it reuses that script's helpers and constants and checks the fit against the
robot document). Same world frame as the robot: the robot docked with its axle over the origin, facing +Y; floor Z = 0.
Printed parts are named S_*, purchased parts SR_*.

Panels: base (floor plate), front (stepped contact face with the pin and LED blocks, printed on its side), two side
walls (the right one carries the DC jack), back (carries the beacon board, standing vertically) and top. Rails on the inside of the front and back panels
take M3 self-tapping screws from the side walls, from the top and from under the base.
"""
import math

import FreeCAD as App
import Part
from FreeCAD import Vector as V

SDOC = "CDTP_Station"

# ---- matched to the robot (build_robot.py, interfaces.md L3) ----
PAD_FACE_Y = BUMPER_Y + 4.0            # front face of the robot's contact pads
PAD_X = (-22.0, 0.0, 22.0)             # +V, detect, GND
PAD_Z = 100.0                          # pad centres (pads span Z 90-110)
IR_DOME_ZW = IR_Z0 + IR_DOME_Z         # robot receiver dome height (~146.5)

# ---- pogo pins (generic spring contact, Ø3 barrel, 16 mm long, 2.5 mm travel; check the ones you buy) ----
POGO_D, POGO_L, POGO_TRAVEL = 3.0, 16.0, 2.5
PIN_PROTRUDE = 3.0                     # +V and GND pins stick out this far from the face
DETECT_PROTRUDE = 2.4                  # detect pin is shorter: it touches last

# ---- tower ----
FACE_Y = PAD_FACE_Y + 4.0              # the leaning robot's bumper rests on this face (pins compress ~1.6 mm)
UPPER_Y = 78.0                         # upper face set back: clears the robot's IR head when it leans
STEP_Z = 128.0                         # below the IR wire bundle under the robot's head
TOWER_X, TOWER_Y1, TOWER_Z = 40.0, 105.0, 165.0
T = 3.0                                # panel thickness
IX = TOWER_X - T                       # inner half width = front/back panel half width
TOP_Z = TOWER_Z - T                    # underside of the top panel
BASE_X, BASE_T = 56.0, 5.0             # base plate half width; it runs Y FACE_Y..TOWER_Y1
BEACON = ((-14.0, 25.0), (0.0, 0.0), (14.0, -25.0))   # (x, yaw deg) of the IR LEDs; yaw + = toward +X
PERF_S = (70.0, 50.0)                  # 50 x 70 perfboard standing on the back panel: width X, height Z
PERF_Z0, PERF_STANDOFF = 20.0, 6.0     # board bottom edge, gap behind it for solder joints
JACK_D, JACK_YZ = 8.0, (86.0, 90.0)    # 5.5/2.1 panel DC jack in the right side wall, above the board, behind the pins

# ---- joints: M3 self-tapping screws into 2.7 mm pilot holes in 10 x 8 mm rails ----
RAIL_D, RAIL_H = 10.0, 8.0             # rail depth from the panel's outer face, rail height
PILOT_R, PILOT_DEPTH = 1.35, 9.0
SCREW_X = 24.0                         # base and top screws, clear of the LED and side-screw holes
CB_D, CB_H = 6.5, 3.0                  # counterbore for the screw heads under the base
MOUNT_D = 4.5                          # floor screws (or use double-sided tape)
MOUNTS = [(sx * 48.0, y) for sx in (1, -1) for y in (FACE_Y + 10.0, TOWER_Y1 - 10.0)]

RAIL_Y = (FACE_Y + RAIL_D / 2, TOWER_Y1 - RAIL_D / 2)          # front, back rail screw lines
TOP_RAIL_Y = (UPPER_Y + RAIL_D / 2, TOWER_Y1 - RAIL_D / 2)
# side-wall screws (y, z): front bottom rail, pogo block, front top rail, back bottom rail, back top rail
SIDE_SCREWS = [(RAIL_Y[0], BASE_T + RAIL_H / 2), (FACE_Y + 9.0, PAD_Z), (TOP_RAIL_Y[0], TOP_Z - RAIL_H / 2),
               (RAIL_Y[1], BASE_T + RAIL_H / 2), (RAIL_Y[1], TOP_Z - RAIL_H / 2)]


def side_pilots():
    """Pilot holes running inward from both side walls into the rail and block ends."""
    return [cyl(PILOT_R, PILOT_DEPTH + 1, V(sx * (IX + 1), y, z), V(-sx, 0, 0))
            for sx in (1, -1) for y, z in SIDE_SCREWS]


def down_pilots(points, z_top):
    return [cyl(PILOT_R, PILOT_DEPTH + 1, V(x, y, z_top - PILOT_DEPTH), V(0, 0, 1)) for x, y in points]


def up_pilots(points):
    return [cyl(PILOT_R, PILOT_DEPTH + 1, V(x, y, BASE_T - 1), V(0, 0, 1)) for x, y in points]


def front_panel():
    """Stepped contact face, pin block, LED block and two rails; a pure extrusion along X, so it prints on its side."""
    pin_block_y1 = FACE_Y + POGO_L + 2
    parts = [box(-IX, IX, FACE_Y, FACE_Y + T, BASE_T, STEP_Z),                       # lower face
             box(-IX, IX, FACE_Y, UPPER_Y + T, STEP_Z - T, STEP_Z),                   # step
             box(-IX, IX, UPPER_Y, UPPER_Y + T, STEP_Z - T, TOP_Z),                   # upper face
             box(-IX, IX, FACE_Y, FACE_Y + RAIL_D, BASE_T, BASE_T + RAIL_H),          # bottom rail
             box(-IX, IX, UPPER_Y, UPPER_Y + RAIL_D, TOP_Z - RAIL_H, TOP_Z),          # top rail
             box(-IX, IX, FACE_Y, pin_block_y1, PAD_Z - 12, PAD_Z + 12),              # pogo pin block
             box(-IX, IX, UPPER_Y, UPPER_Y + 14, IR_DOME_ZW - 6, IR_DOME_ZW + 6)]     # IR LED block
    body = parts[0].fuse(parts[1:])
    cuts = []
    for x in PAD_X:
        protrude = DETECT_PROTRUDE if x == 0 else PIN_PROTRUDE
        cuts.append(cyl(POGO_D / 2 + 0.05, POGO_L - protrude + 1, V(x, FACE_Y - 1, PAD_Z), V(0, 1, 0)))
        cuts.append(cyl(1.0, POGO_L + 10, V(x, FACE_Y, PAD_Z), V(0, 1, 0)))          # wire behind the pin
    for x, yaw in BEACON:
        d = V(math.sin(math.radians(yaw)), -math.cos(math.radians(yaw)), 0)           # LEDs look toward -Y
        p = V(x, UPPER_Y + 8.0, IR_DOME_ZW)
        cuts.append(cyl(3.0, 12, p, d))                       # 5 mm LED, pushed in from the front; rim seats at p
        cuts.append(cyl(1.6, 12, p - d * 10, d))                                       # legs into the tower
    cuts += side_pilots()
    cuts += up_pilots([(sx * SCREW_X, RAIL_Y[0]) for sx in (1, -1)])
    cuts += down_pilots([(sx * SCREW_X, TOP_RAIL_Y[0]) for sx in (1, -1)], TOP_Z)
    # hexagons in the lower face below the pin block (the bumper rests higher up)
    cuts += hex_cells("y", FACE_Y - 0.5, FACE_Y + T + 0.5, -IX, IX, BASE_T + RAIL_H, PAD_Z - 12)
    return cut_all(body, cuts)


def back_panel():
    """Back wall with two rails and four standoffs that hold the beacon board upright."""
    y0 = TOWER_Y1 - T
    body = box(-IX, IX, y0, TOWER_Y1, BASE_T, TOP_Z).fuse([
        box(-IX, IX, TOWER_Y1 - RAIL_D, TOWER_Y1, BASE_T, BASE_T + RAIL_H),
        box(-IX, IX, TOWER_Y1 - RAIL_D, TOWER_Y1, TOP_Z - RAIL_H, TOP_Z)])
    holes = [(sx * (PERF_S[0] / 2 - 3), PERF_Z0 + z) for sx in (1, -1) for z in (3, PERF_S[1] - 3)]
    for x, z in holes:
        body = body.fuse(cyl(3.5, PERF_STANDOFF, V(x, y0, z), V(0, -1, 0)))
    cuts = [cyl(PILOT_R, PILOT_DEPTH, V(x, y0 - PERF_STANDOFF - 0.01, z), V(0, 1, 0)) for x, z in holes]
    cuts += side_pilots()
    cuts += up_pilots([(sx * SCREW_X, RAIL_Y[1]) for sx in (1, -1)])
    cuts += down_pilots([(sx * SCREW_X, TOP_RAIL_Y[1]) for sx in (1, -1)], TOP_Z)
    keep = [(x - 5, x + 5, z - 5, z + 5) for x, z in holes]
    cuts += hex_cells("y", y0, TOWER_Y1, -IX, IX, BASE_T + RAIL_H, TOP_Z - RAIL_H, keep)
    return cut_all(body, cuts)


def side_wall(side):
    """Flat stepped side wall, hex pattern, five screws into the front and back panels. Right wall for side = +1."""
    x0, x1 = (IX, TOWER_X) if side > 0 else (-TOWER_X, -IX)
    body = box(x0, x1, FACE_Y, TOWER_Y1, BASE_T, STEP_Z).fuse(box(x0, x1, UPPER_Y, TOWER_Y1, STEP_Z - 1, TOP_Z))
    cuts = [cyl(M3_CLR / 2, T + 2, V(x0 - 1, y, z), V(1, 0, 0)) for y, z in SIDE_SCREWS]
    keep = [(y - 6, y + 6, z - 6, z + 6) for y, z in SIDE_SCREWS]
    if side > 0:                                                                  # DC jack
        cuts.append(cyl(JACK_D / 2, T + 2, V(x0 - 1, JACK_YZ[0], JACK_YZ[1]), V(1, 0, 0)))
        keep.append((JACK_YZ[0] - 8, JACK_YZ[0] + 8, JACK_YZ[1] - 8, JACK_YZ[1] + 8))
    cuts += hex_cells("x", x0, x1, FACE_Y, UPPER_Y, BASE_T, STEP_Z, keep)
    cuts += hex_cells("x", x0, x1, UPPER_Y, TOWER_Y1, BASE_T, TOP_Z, keep)
    return cut_all(body, cuts)


def top_panel():
    body = box(-TOWER_X, TOWER_X, UPPER_Y, TOWER_Y1, TOP_Z, TOWER_Z)
    cuts = [cyl(M3_CLR / 2, T + 2, V(sx * SCREW_X, y, TOP_Z - 1), V(0, 0, 1)) for sx in (1, -1) for y in TOP_RAIL_Y]
    cuts.append(cyl(2.55, T + 2, V(0, (TOP_RAIL_Y[0] + TOP_RAIL_Y[1]) / 2, TOP_Z - 1), V(0, 0, 1)))   # power LED
    return cut_all(body, cuts)


def base_plate():
    """Floor plate: counterbored screws up into the front and back rails, four floor-mount holes, hex pattern."""
    body = box(-BASE_X, BASE_X, FACE_Y, TOWER_Y1, 0, BASE_T)
    screws = [(sx * SCREW_X, y) for sx in (1, -1) for y in RAIL_Y]
    cuts = []
    for x, y in screws:
        cuts.append(cyl(M3_CLR / 2, BASE_T + 2, V(x, y, -1), V(0, 0, 1)))
        cuts.append(cyl(CB_D / 2, CB_H + 1, V(x, y, -1), V(0, 0, 1)))
    cuts += [cyl(MOUNT_D / 2, BASE_T + 2, V(x, y, -1), V(0, 0, 1)) for x, y in MOUNTS]
    keep = [(-TOWER_X - 1, TOWER_X + 1, FACE_Y, FACE_Y + RAIL_D + 1),            # under the front panel
            (-TOWER_X - 1, TOWER_X + 1, TOWER_Y1 - RAIL_D - 1, TOWER_Y1)]       # under the back panel
    keep += [(sx * TOWER_X - 2, sx * TOWER_X + 2, FACE_Y, TOWER_Y1) for sx in (1, -1)]   # under the side walls
    keep += [(sx * (IX + 1.5) - 2, sx * (IX + 1.5) + 2, FACE_Y, TOWER_Y1) for sx in (1, -1)]
    keep += [(x - 6, x + 6, y - 6, y + 6) for x, y in MOUNTS]
    cuts += hex_cells("z", 0, BASE_T, -BASE_X, BASE_X, FACE_Y, TOWER_Y1, keep)
    return cut_all(body, cuts)


def pogo_pin(x, protrude):
    """Reference: barrel + plunger, extended."""
    tip_y = FACE_Y - protrude
    barrel = cyl(POGO_D / 2, POGO_L - protrude - 1.0, V(x, FACE_Y, PAD_Z), V(0, 1, 0))
    plunger = cyl(0.75, protrude + 1.0, V(x, tip_y, PAD_Z), V(0, 1, 0))
    return barrel.fuse(plunger)


def led(p, d, h=8.6, legs=12.0):
    """Reference 5 mm LED: rim at p, dome toward unit vector d, two legs behind."""
    s = cyl(2.9, 1.0, p, d).fuse([cyl(2.5, h - 3.5, p, d), Part.makeSphere(2.5, p + d * (h - 2.5))])
    side = d.cross(V(0, 0, 1)) if abs(d.z) < 0.9 else V(1, 0, 0)
    side.normalize()
    for k in (-1.27, 1.27):
        s = s.fuse(cyl(0.25, legs, p + side * k, d * -1))
    return s


def dc_jack():
    """Reference panel jack: flange and nut outside the right wall, body and tabs inside."""
    y, z = JACK_YZ
    flange = cyl(5.5, 1.5, V(TOWER_X, y, z), V(1, 0, 0))
    body = cyl(JACK_D / 2 - 0.1, 14.0, V(TOWER_X, y, z), V(-1, 0, 0))
    tabs = box(TOWER_X - 20, TOWER_X - 14, y - 3, y + 3, z - 0.3, z + 0.3)
    return flange.fuse([body, tabs])


def build_station():
    if SDOC in App.listDocuments():
        App.closeDocument(SDOC)
    doc = App.newDocument(SDOC)

    def add(shape, name, color, transp=0):
        o = doc.addObject("Part::Feature", name)
        o.Shape = shape
        if App.GuiUp:
            o.ViewObject.ShapeColor = color
            o.ViewObject.Transparency = transp
        return o

    grey = (0.85,) * 3
    add(base_plate(), "S_Base", grey)
    add(front_panel(), "S_Front", grey)
    add(side_wall(1), "S_SideWall_R", grey)
    add(side_wall(-1), "S_SideWall_L", grey)
    add(back_panel(), "S_Back", grey)
    add(top_panel(), "S_Top", grey)
    for x, label in zip(PAD_X, ("plus", "detect", "gnd")):
        add(pogo_pin(x, DETECT_PROTRUDE if x == 0 else PIN_PROTRUDE), "SR_Pogo_" + label, (0.85, 0.65, 0.2))
    for i, (x, yaw) in enumerate(BEACON):
        d = V(math.sin(math.radians(yaw)), -math.cos(math.radians(yaw)), 0)
        add(led(V(x, UPPER_Y + 8.0, IR_DOME_ZW), d), "SR_IRLed_%d" % i, (0.25, 0.25, 0.45))
    add(led(V(0, (TOP_RAIL_Y[0] + TOP_RAIL_Y[1]) / 2, TOP_Z - 2.0), V(0, 0, 1), legs=6.0), "SR_PowerLed", (0.1, 0.8, 0.2))
    add(dc_jack(), "SR_DCJack", (0.15,) * 3)
    py1 = TOWER_Y1 - T - PERF_STANDOFF
    add(box(-PERF_S[0] / 2, PERF_S[0] / 2, py1 - 1.6, py1, PERF_Z0, PERF_Z0 + PERF_S[1]), "SR_Perfboard",
        (0.72, 0.55, 0.3))
    doc.recompute()
    return doc


build_station()
