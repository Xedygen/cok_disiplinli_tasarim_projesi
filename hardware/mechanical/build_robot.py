"""ÇDTP balancing robot: full chassis model.

Run inside FreeCAD: exec(open(<copy of this file>).read()). Snap FreeCAD can only read files under
~/snap/freecad/common, so copy this file and ref/tt-motor.step to REF_DIR first.

World frame: X = axle (right +), Y = forward, Z = up. Origin on the floor under the axle midpoint. Units: mm.
Printed parts are named P_*, purchased parts R_* (reference only), hardware HW_*.
"""
import math
import FreeCAD as App
import Part
from FreeCAD import Vector as V, Matrix

REF_DIR = "/home/xedygen/snap/freecad/common/cdtp"
DOC = "CDTP_Robot"
exec(open(REF_DIR + "/parts_lib.py").read())      # purchased-part models
exec(open(REF_DIR + "/wiring.py").read())         # cable runs

# ---- purchased parts (parts.md) ----
WHEEL_D, WHEEL_W, WHEEL_GAP = 65.0, 30.0, 4.0
BAT = (19.8, 66.0, 24.5)              # battery on its side: X, Y, Z
GB_T = 18.6                           # gearbox thickness along the shaft
BOX = (95.0, 50.0, 20.0)              # aspirin carton: X, Y, Z
M3_CLR, NUT_AF, NUT_H = 3.4, 5.5, 2.4
NUT_POCKET, NUT_SLOT_H = NUT_AF + 0.4, NUT_H + 0.4

AXLE_Z = WHEEL_D / 2

# ---- layer 1: battery bay + motor walls ----
XI = BAT[0] / 2 + 0.5                 # bay half width
WALL = 13.0
XO = XI + WALL                        # wall outer face = gearbox inner face
GB_X = XO + GB_T / 2
GB_OUT = XO + GB_T
WHEEL_IN = GB_OUT + WHEEL_GAP
YL, Z0, ZT, ZW = 36.0, 17.5, 20.0, 54.0
MOTOR_HOLES = [(-20.6, AXLE_Z - 8.8), (-20.6, AXLE_Z + 8.8)]   # (y, z) on the gearbox
L1_JOINTS = [(sx * (XI + WALL / 2), sy * 31.0) for sx in (1, -1) for sy in (1, -1)]

# ---- encoders: printed 20-slot disc on the inner shaft, LM393 slot sensor underneath ----
DISC_D, DISC_T, DISC_SLOTS = 35.0, 1.6, 20
DISC_X = XO - 4.3                     # disc mid-plane |x|
POCKET_R = DISC_D / 2 + 1.0
OPTO = (12.4, 6.3, 11.0)              # slot sensor body X, Y, Z (5 mm slot across X)
OPTO_TOP = AXLE_Z - DISC_D / 2 + 5.0  # disc dips 5 mm into the slot
ENC_PCB = (14.0, 32.0, 1.6)
ENC_PCB_TOP = OPTO_TOP - OPTO[2]
ENC_PCB_Y0 = -OPTO[1] / 2             # opto sits at the PCB's rear end, PCB runs forward
ENC_HOLE_Y = ENC_PCB_Y0 + ENC_PCB[1] - 3.0

# ---- motor hoods (hex pattern, bolted to the layer-1 wall above the gearbox) ----
HOOD_Y0, HOOD_Y1, HOOD_Z0, HOOD_Z1 = -58.0, 20.0, 24.0, 47.0
HOOD_WHEEL_Y = -34.0                  # outer side only closes behind the wheel
HOOD_SCREWS = [(-23.0, 49.5), (23.0, 49.5)]   # (y, z) M3 x 10 into the wall's outer face, clear of the disc slot

# ---- wheel encoder: diametric magnet on the wheel's outer face, AS5600 on an arm from the hood top ----
# (replaces the old slot disc + LM393; the frame keeps its disc slots, already printed)
MAG_D, MAG_T = 6.2, 2.6               # pocket for a 6 x 2.5 mm diametric magnet
CAP_R, CAP_T = 7.0, 3.5               # printed cap glued centred on the wheel hub's outer face
CAP_X = WHEEL_IN + WHEEL_W            # 76: wheel outer face
AS_PCB = (23.0, 23.0, 1.6)            # AS5600 module, chip centred, chip side toward the magnet
AS_HOLE_S = 16.0                      # its 4 corner holes: ~16 mm square (measured off the product photo), M3 passes
CHIP_H, AIR_GAP, WIRE_GAP = 1.5, 1.8, 2.5   # SOIC-8 height; magnet-chip gap (datasheet 0.5-3); jumper wires under the PCB
PCB_X0 = CAP_X + CAP_T + AIR_GAP + CHIP_H   # 82.8: PCB chip side
# The arm is part of the hood: a beam runs forward from the hood top, in front of the tyre, out past the wheel.
# The sensor plate is a separate part screwed on top of the beam end (2 x M3 x 10, slotted along X to set the gap),
# so the wheel comes off after 2 screws. The module hangs on 4 printed standoffs (M3 x 8 self-tapping) that leave
# room for the jumper wires soldered flat on its back; they leave upward between the top standoffs.
# In front of the tyre (not behind) so its weight moves the centre of mass forward.
ARM_YI, ARM_YO, ARM_Z0, WEB_T = 36.0, 46.0, 43.0, 3.0   # beam y ARM_YI..ARM_YO (wheel radius 32.5), z ARM_Z0..top
PLATE_X0 = PCB_X0 + AS_PCB[2] + WIRE_GAP                 # 86.9: plate inner face
PLATE_T, PLATE_H = 3.5, 12.5                             # plate thickness; half size around the axle
FOOT_X0, FOOT_T = 74.0, 3.0                              # foot on the beam top, z HOOD_Z1..+FOOT_T
ARM_X1 = PLATE_X0 - 0.5                                  # beam end, 0.5 mm short of the plate
BLOCK_Z0 = 37.0                                          # beam end thickened down for 10 mm of thread
ARM_SCREWS_X = (77.5, 83.0)                              # at y = (ARM_YI + ARM_YO) / 2, slots +-1.5 mm in X

# ---- decks ----
DECK_X = 44.5                         # half width; side walls stay 1.5 mm inside the wheels
SKIN = 2.0                            # hex-pattern wall thickness
HEX_AF, HEX_WEB, HEX_MARGIN = 6.0, 2.0, 3.0
L2_Z, L2_T, L2_Y = ZW, 3.0, 50.0
L3_Z, L3_T, L3_Y = 95.0, 3.0, 50.0
L4_Z, L4_T, L4_X, L4_Y0, L4_Y1 = 135.0, 5.0, 56.0, -51.0, 51.0   # box layer, centred over the axle
L2_POSTS = [(sx * 40.0, sy * 20.0) for sx in (1, -1) for sy in (1, -1)]
L3_POSTS = [(sx * 40.0, sy * 42.0) for sx in (1, -1) for sy in (1, -1)]
POST_D = 9.0
PERF = (70.0, 90.0, 1.6)              # perfboard carrying ESP32-S3, TB6612FNG, MPU6050
PERF_HOLES = [(sx * 33.0, sy * 43.0) for sx in (1, -1) for sy in (1, -1)]
SWITCH_CUT = (19.2, 12.9)             # KCD11 mini rocker
BOX_CY = 3.0                          # box sits a bit back to cancel the bumper
BUMPER_Y = L4_Y1                      # bumper back face
IR_BODY = (6.2, 5.2, 7.1)             # VS1838B body X, Y, Z (ref/vs1838b.step)
IR_Y = BUMPER_Y + 8.0                 # receiver body centre
IR_Z0 = L4_Z + L4_T + 3.0             # body bottom
IR_DOME_Z = 3.5                       # dome centre above the body bottom
IR_AIM = ((0.0, 0.0, 1.5), (18.0, -35.0, 2.5), (-18.0, 35.0, 2.5))   # (x, yaw deg, aperture r); centre narrowest
LED_X = -26.0


def box(x0, x1, y0, y1, z0, z1):
    return Part.makeBox(x1 - x0, y1 - y0, z1 - z0, V(x0, y0, z0))


def cyl(r, h, base, d):
    return Part.makeCylinder(r, h, base, d)


def hexprism(af, h, base, axis):
    r = af / math.sqrt(3)
    pts = [V(r * math.cos(math.radians(30 + 60 * i)), r * math.sin(math.radians(30 + 60 * i)), 0) for i in range(7)]
    f = Part.Face(Part.makePolygon(pts)).extrude(V(0, 0, h))
    f.Placement = App.Placement(base, App.Rotation(V(0, 0, 1), axis))
    return f


def nut_slot(x, y, z_bottom, open_dir, length):
    """Horizontal slot for an M3 nut, entered from the side. open_dir is a unit vector in X or Y."""
    w, h = NUT_POCKET, NUT_SLOT_H
    if abs(open_dir.x) > 0:
        x0, x1 = sorted((x, x + open_dir.x * length))
        return box(x0, x1, y - w / 2, y + w / 2, z_bottom, z_bottom + h).fuse(
            hexprism(NUT_POCKET, h, V(x, y, z_bottom), V(0, 0, 1)))
    y0, y1 = sorted((y, y + open_dir.y * length))
    return box(x - w / 2, x + w / 2, y0, y1, z_bottom, z_bottom + h).fuse(
        hexprism(NUT_POCKET, h, V(x, y, z_bottom), V(0, 0, 1)))


def cut_all(shape, cuts):
    return shape.cut(cuts).removeSplitter() if cuts else shape   # one multi-tool boolean, much faster


# ---------------------------------------------------------------- printed parts
def layer1_frame():
    body = box(-XO, XO, -YL, YL, Z0, ZT)                                     # tray
    for s in (1, -1):
        body = body.fuse(box(*sorted((s * XI, s * XO)), -YL, YL, Z0, ZW))      # walls
    body = body.fuse(box(-XI, XI, BAT[1] / 2 + 0.5, YL, ZT, AXLE_Z + BAT[2] / 2))   # front stop
    body = body.fuse(box(-XI, XI, -YL, -BAT[1] / 2 - 0.5, ZT, ZT + 5))             # rear lip, leads exit above
    cuts = []
    for s in (1, -1):
        d = V(s, 0, 0)
        cuts.append(cyl(5.5, 3.0, V(s * (XO - 2.6), 0, AXLE_Z), d))            # shaft + disc hub through the skin
        cuts.append(cyl(POCKET_R, 7.0, V(s * (XO - 9.5), 0, AXLE_Z), d))       # encoder disc pocket
        cuts.append(box(*sorted((s * (XO - 9.5), s * (XO - 2.5))), -POCKET_R, POCKET_R, AXLE_Z, ZW + 1))
        # ^ open to the top: the disc drops in before layer 2, then the motor shaft is pressed into its hub
        cuts.append(box(*sorted((s * (DISC_X - OPTO[0] / 2 - 0.5), s * (XO + 0.5))),
                        -OPTO[1] / 2 - 0.5, OPTO[1] / 2 + 0.5, Z0 - 1, OPTO_TOP + 0.5))   # slot sensor
        for y, z in MOTOR_HOLES:
            cuts.append(cyl(M3_CLR / 2, WALL + 2, V(s * (XI - 1), y, z), d))   # M3 x 30 through gearbox + wall
            cuts.append(hexprism(NUT_POCKET, XO - 8.8 - XI, V(s * (XI - 0.01), y, z), d))
        cuts.append(cyl(2.3, 2.0, V(s * (XO - 2.0), -11.2, AXLE_Z), d))        # gearbox locating nub
        # encoder spacer screw: M3 x 16 up from under the sensor PCB, nut slot entered from the bay
        cuts.append(cyl(M3_CLR / 2, 8.0, V(s * DISC_X, ENC_HOLE_Y, Z0 - 1), V(0, 0, 1)))
        cuts.append(nut_slot(s * DISC_X, ENC_HOLE_Y, Z0 + 3.0, V(-s, 0, 0), DISC_X - XI + 1))
    for s in (1, -1):
        for y, z in HOOD_SCREWS:                                               # motor hood, M3 x 10
            cuts.append(cyl(M3_CLR / 2, 10.0, V(s * (XO + 1), y, z), V(-s, 0, 0)))
            cuts.append(box(*sorted((s * (XO - 6.4), s * (XO - 6.4 + NUT_SLOT_H))), y - NUT_POCKET / 2,
                            y + NUT_POCKET / 2, z - NUT_POCKET / 2, ZW + 1))
    for x, y in L1_JOINTS:                                                     # layer 2 screws, M3 x 10
        cuts.append(cyl(M3_CLR / 2, 12.0, V(x, y, ZW - 11.0), V(0, 0, 1)))
        cuts.append(nut_slot(x, y, ZW - 6.4, V(0, math.copysign(1, y), 0), YL - abs(y) + 1))
    return cut_all(body, cuts)


def motor_hood():
    """Right-side hood over the TT motor (mirror for the left). Prints upside down, top plate on the bed."""
    x0, x1, t = XO, DECK_X, SKIN
    top_z = HOOD_Z1 - t
    parts = [box(x0, x1, HOOD_Y0, HOOD_Y1, top_z, HOOD_Z1),                     # top
             box(x0, x1, HOOD_Y0, HOOD_Y0 + t, HOOD_Z0, HOOD_Z1),               # rear, round the motor can
             box(x0, x1, HOOD_Y1 - t, HOOD_Y1, HOOD_Z0, HOOD_Z1),               # front
             box(x1 - t, x1, HOOD_Y0, HOOD_WHEEL_Y, HOOD_Z0, HOOD_Z1),          # outer side behind the wheel
             box(x0, x0 + 2.5, -34.0, 26.5, top_z, ZW - 0.5)]                   # flange against the wall
    body = parts[0]
    for p in parts[1:]:
        body = body.fuse(p)
    cuts = hex_cells("z", top_z, HOOD_Z1, x0 + 2.5, x1, HOOD_Y0 + t, HOOD_Y1 - t)
    cuts += hex_cells("y", HOOD_Y0, HOOD_Y0 + t, x0, x1, HOOD_Z0, top_z)
    cuts += hex_cells("x", x1 - t, x1, HOOD_Y0 + t, HOOD_WHEEL_Y, HOOD_Z0, top_z)
    cuts += [cyl(M3_CLR / 2, 5, V(x0 - 1, y, z), V(1, 0, 0)) for y, z in HOOD_SCREWS]
    cuts.append(box(GB_X - 3.5, GB_X + 3.5, -55.0, -49.0, top_z - 1, HOOD_Z1 + 1))   # motor wires out the top
    return cut_all(body, cuts).fuse(encoder_arm()).removeSplitter()


def encoder_arm():
    """AS5600 beam of the right hood: the hood top carried forward, then out in front of the tyre (|y| > wheel
    radius) past the wheel, thickened at the end where the sensor plate screws on."""
    x0, ym = XO + 2.5, (ARM_YI + ARM_YO) / 2
    body = box(x0, DECK_X, HOOD_Y1 - SKIN, ARM_YI, HOOD_Z1 - SKIN, HOOD_Z1).fuse(    # hood top carried forward
        box(x0, ARM_X1, ARM_YI, ARM_YO, ARM_Z0, HOOD_Z1)).fuse(                     # beam in front of the tyre
        box(DECK_X - SKIN, ARM_X1, ARM_YO - WEB_T, ARM_YO, HOOD_Z0, HOOD_Z1)).fuse( # web under the beam
        box(FOOT_X0, ARM_X1, ARM_YI, ARM_YO, BLOCK_Z0, HOOD_Z1))                    # thread block
    for x in ARM_SCREWS_X:                                                          # M3 self-tapping pilot
        body = body.cut(cyl(1.3, 11.0, V(x, ym, HOOD_Z1 - 10.5), V(0, 0, 1)))
    return body


def encoder_plate():
    """Right AS5600 plate (mirror for the left): faces the wheel outside it, foot on the beam end, 4 standoffs."""
    x1, ym, zc = PLATE_X0 + PLATE_T, (ARM_YI + ARM_YO) / 2, AXLE_Z
    top = HOOD_Z1 + FOOT_T
    body = box(PLATE_X0, x1, -PLATE_H, PLATE_H, zc - PLATE_H, top).fuse(            # around the module
        box(PLATE_X0, x1, PLATE_H, ARM_YO, BLOCK_Z0, top)).fuse(                    # forward to the beam
        box(FOOT_X0, x1, ARM_YI, ARM_YO, HOOD_Z1, top))                             # foot on the beam top
    h = AS_HOLE_S / 2
    pcb_back = PCB_X0 + AS_PCB[2]
    for dy in (-h, h):
        for dz in (-h, h):
            body = body.fuse(cyl(3.0, PLATE_X0 - pcb_back + 0.1, V(pcb_back, dy, zc + dz), V(1, 0, 0)))
            body = body.cut(cyl(1.3, 20.0, V(pcb_back - 1, dy, zc + dz), V(1, 0, 0)))    # M3 self-tapping
    for x in ARM_SCREWS_X:                                                          # slots: +-1.5 mm sets the gap
        slot = box(x - 1.5, x + 1.5, ym - M3_CLR / 2, ym + M3_CLR / 2, HOOD_Z1 - 1, top + 1)
        for e in (-1.5, 1.5):
            slot = slot.fuse(cyl(M3_CLR / 2, FOOT_T + 2, V(x + e, ym, HOOD_Z1 - 1), V(0, 0, 1)))
        body = body.cut(slot)
    return body.removeSplitter()


def magnet_cap():
    """Cap glued on the wheel's outer face, magnet pocket open outward. Built at the origin, axis on X."""
    return cyl(CAP_R, CAP_T, V(0, 0, 0), V(1, 0, 0)).cut(cyl(MAG_D / 2, MAG_T + 1, V(CAP_T - MAG_T, 0, 0), V(1, 0, 0)))


def as5600(s):
    """AS5600 module + magnet, reference only, for side s (+1 right)."""
    pcb_x0 = PCB_X0
    h = AS_PCB[0] / 2
    pcb = box(pcb_x0, pcb_x0 + AS_PCB[2], -h, h, AXLE_Z - h, AXLE_Z + h)
    chip = box(pcb_x0 - CHIP_H, pcb_x0, -2.5, 2.5, AXLE_Z - 2, AXLE_Z + 2)
    mag = cyl(3.0, 2.5, V(CAP_X + CAP_T - 2.5, 0, AXLE_Z), V(1, 0, 0))
    out = []
    for k, sh, c in (("pcb", pcb, (0.1, 0.3, 0.7)), ("chip", chip, (0.1, 0.1, 0.1)), ("magnet", mag, (0.6, 0.6, 0.65))):
        out.append((k, sh if s > 0 else sh.mirror(V(0, 0, 0), V(1, 0, 0)), c))
    return out


def encoder_disc():
    """20-slot disc, built at the origin with its axis on X. Push-fit on the TT inner shaft (D profile)."""
    disc = cyl(DISC_D / 2, DISC_T, V(0, 0, 0), V(1, 0, 0))
    hub_len = (DISC_X + DISC_T / 2) - (XO - 9.0)                              # plate face to the 9 mm stub's end
    disc = disc.fuse(cyl(4.5, hub_len, V(0, 0, 0), V(1, 0, 0)))
    bore = cyl(2.75, 9.0, V(-1, 0, 0), V(1, 0, 0)).common(box(-1, 8, -2.75, 2.75, -1.9, 1.9))
    disc = disc.cut(bore)
    pitch = 360.0 / DISC_SLOTS
    for i in range(DISC_SLOTS):
        slot = box(-1, DISC_T + 1, DISC_D / 2 - 5.0, DISC_D / 2 + 1, -1.4, 1.4)
        slot.rotate(V(0, 0, 0), V(1, 0, 0), i * pitch)
        disc = disc.cut(slot)
    return disc.removeSplitter()


def encoder_spacer():
    h = Z0 - ENC_PCB_TOP
    return cyl(3.5, h, V(0, 0, 0), V(0, 0, 1)).cut(cyl(M3_CLR / 2, h + 2, V(0, 0, -1), V(0, 0, 1)))


def hex_cells(axis, a0, a1, u0, u1, z0, z1, keep_out=()):
    """Hexagonal through-holes (vertex up, so they print without supports) for a wall whose thickness runs along
    `axis` ('x' or 'y') from a0 to a1 and which spans u0..u1 along the other horizontal axis, z0..z1 vertically.
    axis 'z' is a horizontal plate: u0..u1 runs along X and z0..z1 along Y.
    keep_out: (u0, u1, z0, z1) rectangles left solid."""
    r = HEX_AF / math.sqrt(3)
    dx, dz = HEX_AF + HEX_WEB, (HEX_AF + HEX_WEB) * math.sqrt(3) / 2
    lo_u, hi_u, lo_z, hi_z = u0 + HEX_MARGIN + HEX_AF / 2, u1 - HEX_MARGIN - HEX_AF / 2, z0 + HEX_MARGIN + r, z1 - HEX_MARGIN - r
    cells, row = [], 0
    zc = lo_z
    while zc <= hi_z + 1e-6:
        uc = (lo_u + hi_u) / 2 - math.floor((hi_u - lo_u) / 2 / dx) * dx + (dx / 2 if row % 2 else 0)
        while uc <= hi_u + 1e-6:
            if uc >= lo_u - 1e-6 and not any(uc + HEX_AF / 2 > k[0] and uc - HEX_AF / 2 < k[1]
                                             and zc + r > k[2] and zc - r < k[3] for k in keep_out):
                pts = []
                for i in range(7):
                    th = math.radians(90 + 60 * i)
                    u, w = uc + r * math.cos(th), zc + r * math.sin(th)
                    pts.append({"x": V(a0 - 1, u, w), "y": V(u, a0 - 1, w), "z": V(u, w, a0 - 1)}[axis])
                ext = {"x": V(a1 - a0 + 2, 0, 0), "y": V(0, a1 - a0 + 2, 0), "z": V(0, 0, a1 - a0 + 2)}[axis]
                cells.append(Part.Face(Part.makePolygon(pts)).extrude(ext))
            uc += dx
        zc += dz
        row += 1
    return cells


def deck_walls(z_top, half_x, y0, y1, height, posts, sides, rear_cut=None, front=False):
    """Hex-pattern skirt walls standing on a deck (z_top = deck top face). sides: close the left/right edges.
    rear_cut: (x0, x1, z0, z1) opening in the rear wall."""
    z1 = z_top + height
    walls, cells = [], []
    post_keep = [(y - POST_D / 2 - 1.5, y + POST_D / 2 + 1.5, z_top, z1) for _, y in posts]
    if sides:
        for sx in (1, -1):
            a0, a1 = sorted((sx * (half_x - SKIN), sx * half_x))
            walls.append(box(a0, a1, y0, y1, z_top, z1))
            cells += hex_cells("x", a0, a1, y0, y1, z_top, z1, post_keep)
    walls.append(box(-half_x, half_x, y0, y0 + SKIN, z_top, z1))
    keep = [(rear_cut[0] - 2, rear_cut[1] + 2, rear_cut[2] - 2, rear_cut[3] + 2)] if rear_cut else []
    cells += hex_cells("y", y0, y0 + SKIN, -half_x, half_x, z_top, z1, keep)
    if rear_cut:
        cells.append(box(rear_cut[0], rear_cut[1], y0 - 1, y0 + SKIN + 1, rear_cut[2], rear_cut[3]))
    if front:
        walls.append(box(-half_x, half_x, y1 - SKIN, y1, z_top, z1))
        cells += hex_cells("y", y1 - SKIN, y1, -half_x, half_x, z_top, z1)
    shape = walls[0]
    for w in walls[1:]:
        shape = shape.fuse(w)
    return shape, cells


def deck(z, t, half_x, y0, y1, posts, post_top, holes, extra_cuts, walls=None):
    body = box(-half_x, half_x, y0, y1, z, z + t)
    if walls is not None:
        body = body.fuse(walls[0])
        extra_cuts = extra_cuts + walls[1]
    cuts = [cyl(M3_CLR / 2, t + 2, V(x, y, z - 1), V(0, 0, 1)) for x, y in holes]
    for x, y in posts:
        body = body.fuse(cyl(POST_D / 2, post_top - z - t, V(x, y, z + t), V(0, 0, 1)))
        cuts.append(cyl(M3_CLR / 2, 9.0, V(x, y, post_top - 8.5), V(0, 0, 1)))
        cuts.append(nut_slot(x, y, post_top - 6.4, V(math.copysign(1, x), 0, 0), POST_D))
    return cut_all(body, cuts + extra_cuts)


def layer2_deck():
    """Power deck: BMS, 12 V -> 5 V buck, charger module, rocker switch. 10 mm M3 grid for whatever modules we pick."""
    z = L2_Z
    fixed = L1_JOINTS + L2_POSTS
    grid = [(x, y) for x in range(-30, 31, 10) for y in range(-40, 41, 10)
            if all(math.hypot(x - a, y - b) > 8 for a, b in fixed) and not (-17 < x < 7 and y < -36)
            and not (9 < x < 31 and y < -36)]
    cuts = [box(-16, 6, -48, -38, z - 1, z + L2_T + 1)]                         # battery leads up from the bay
    for sx in (1, -1):
        cuts.append(box(*sorted((sx * 31, sx * 38)), -40, -32, z - 1, z + L2_T + 1))    # motor wires from layer 1
        cuts.append(box(*sorted((sx * 12, sx * 23)), 38, 46, z - 1, z + L2_T + 1))      # encoder + dock wires
    sw = (20 - SWITCH_CUT[0] / 2, 20 + SWITCH_CUT[0] / 2, 72 - SWITCH_CUT[1] / 2, 72 + SWITCH_CUT[1] / 2)
    walls = deck_walls(z + L2_T, DECK_X, -L2_Y, L2_Y, L3_Z - z - L2_T - 0.2, L2_POSTS, True, rear_cut=sw, front=True)
    return deck(z, L2_T, DECK_X, -L2_Y, L2_Y, L2_POSTS, L3_Z, L1_JOINTS + grid, cuts, walls)


def layer3_deck():
    """Logic deck: perfboard with ESP32-S3, TB6612FNG and MPU6050 on 6 mm bosses."""
    z = L3_Z
    usb = (-16, 16, z + L3_T + 9, z + L3_T + 27)                                 # ESP32-S3 USB-C ports
    walls = deck_walls(z + L3_T, DECK_X, -L3_Y, L3_Y, L4_Z - z - L3_T - 0.2, L3_POSTS, True, rear_cut=usb)
    body = deck(z, L3_T, DECK_X, -L3_Y, L3_Y, L3_POSTS, L4_Z, L2_POSTS,
                [box(-12, 12, -L3_Y - 1, -38, z - 1, z + L3_T + 1)] +           # wiring pass to the power deck
                [box(*sorted((sx * 12, sx * 23)), 38, 46, z - 1, z + L3_T + 1) for sx in (1, -1)], walls)
    for x, y in PERF_HOLES:
        boss = cyl(3.5, 6.0, V(x, y, z + L3_T), V(0, 0, 1))
        boss = boss.cut(cyl(M3_CLR / 2, 10, V(x, y, z - 1), V(0, 0, 1)))
        body = body.fuse(boss).cut(hexprism(NUT_POCKET, NUT_SLOT_H, V(x, y, z - 0.01), V(0, 0, 1)))
    return body.removeSplitter()


def layer4_top():
    """Top deck: aspirin-box tray only, centred over the axle."""
    z, t = L4_Z, L4_T
    body = box(-L4_X, L4_X, L4_Y0, L4_Y1, z, z + t)
    ix, iy = BOX[0] / 2 + 0.5, BOX[1] / 2 + 0.5
    tray = box(-ix - 2, ix + 2, BOX_CY - iy - 2, BOX_CY + iy + 2, z + t, z + t + 12)
    tray = tray.cut(box(-ix, ix, BOX_CY - iy, BOX_CY + iy, z + t - 0.01, z + t + 13))
    tray = tray.cut(box(-15, 15, BOX_CY - iy - 3, BOX_CY + iy + 3, z + t + 6, z + t + 13))   # finger notches
    body = body.fuse(tray)
    cuts = []
    for sx in (1, -1):                                                          # velcro strap over the box
        cuts.append(box(*sorted((sx * (ix + 3), sx * (ix + 6))), BOX_CY - 11, BOX_CY + 11, z - 1, z + t + 1))
    for x, y in L3_POSTS + [(sx * 20.0, BUMPER_Y - 5) for sx in (1, -1)]:
        cuts.append(cyl(M3_CLR / 2, t + 2, V(x, y, z - 1), V(0, 0, 1)))
        cuts.append(cyl(3.25, 3.5, V(x, y, z + t - 3.5), V(0, 0, 1)))         # heads flush under box / marker
    return cut_all(body, cuts)


def front_bumper():
    """Docking contacts (3 pads: +, detect, -), 3 IR receivers with blinders, charge LED."""
    y0, t = BUMPER_Y, 4.0
    plate = box(-56, 56, y0, y0 + t, 86, L4_Z)
    flange = box(-30, 30, y0 - 10, y0, L4_Z - 4, L4_Z)              # stays clear of the L3 posts
    head = box(-30, 30, y0, y0 + 14, L4_Z + L4_T, L4_Z + L4_T + 18)
    body = plate.fuse(flange).fuse(head).fuse(box(-30, 30, y0, y0 + t, L4_Z, L4_Z + L4_T))
    cuts = []
    for x in (-22.0, 0.0, 22.0):                                                # copper pads, 14 x 20, 0.6 deep
        cuts.append(box(x - 7, x + 7, y0 + t - 0.6, y0 + t + 1, 90, 110))
        cuts.append(cyl(1.5, t + 2, V(x, y0 - 1, 100), V(0, 1, 0)))            # pad wire
    top = L4_Z + L4_T + 18
    for x, yaw, ap in IR_AIM:                     # receiver drops in from the top, legs out underneath
        w, d, _ = IR_BODY
        pocket = box(-w / 2 - 0.2, w / 2 + 0.2, -d / 2 - 0.2, d / 2 + 0.2, IR_Z0, top + 1)
        pocket = pocket.fuse(cyl(ap, 15, V(0, d / 2, IR_Z0 + IR_DOME_Z), V(0, 1, 0)))       # aperture / blinder
        pocket = pocket.fuse(box(-3.6, 3.6, -1.6, 1.6, L4_Z + L4_T - 1, IR_Z0 + 0.1))     # leg channel
        pocket.rotate(V(0, 0, 0), V(0, 0, 1), yaw)
        pocket.translate(V(x, IR_Y, 0))
        cuts.append(pocket)
    cuts.append(cyl(2.6, 20, V(LED_X, IR_Y, L4_Z + L4_T - 1), V(0, 0, 1)))       # charge LED, 5 mm, legs down
    cuts.append(cyl(3.5, t + 2, V(0, y0 - 1, 125), V(0, 1, 0)))                  # IR / LED cable into layer 3
    cuts.append(box(-2.0, 2.0, y0 + 1.5, y0 + t + 1, 124.0, L4_Z + L4_T + 1))      # recessed groove: IR / LED
    # wires run under the head and down this groove, below the face the station touches
    for sx in (1, -1):
        x = sx * 20.0
        cuts.append(cyl(M3_CLR / 2, 6, V(x, y0 - 5, L4_Z - 5), V(0, 0, 1)))
        cuts.append(hexprism(NUT_POCKET, NUT_SLOT_H, V(x, y0 - 5, L4_Z - 4.01), V(0, 0, 1)))
    return cut_all(body, cuts)


# ---------------------------------------------------------------- reference parts
def tt_motor(side):
    ref = Part.read(REF_DIR + "/tt-motor.step")
    rows = [(0, 1, 0), (0, 0, 1), (1, 0, 0)] if side > 0 else [(0, -1, 0), (0, 0, 1), (-1, 0, 0)]
    m = Matrix(*rows[0], side * GB_X, *rows[1], 0, *rows[2], AXLE_Z, 0, 0, 0, 1)
    s = ref.copy()
    s.transformShape(m)
    return s



# ---------------------------------------------------------------- build
def build():
    if DOC in App.listDocuments():
        App.closeDocument(DOC)
    doc = App.newDocument(DOC)

    def add(shape, name, color, transp=0):
        o = doc.addObject("Part::Feature", name)
        o.Shape = shape
        if App.GuiUp:
            o.ViewObject.ShapeColor = color
            o.ViewObject.Transparency = transp
        return o

    def add_parts(prefix, parts, transp=0):
        for suffix, shape, color in parts:
            add(shape, prefix + "_" + suffix, color, transp)

    GREY, DARK, BLUE, YEL, GREEN, RED = (0.85,) * 3, (0.15,) * 3, (0.2, 0.4, 0.9), (0.95, 0.78, 0.0), (0.1, 0.5, 0.2), (0.8, 0.2, 0.2)
    add(layer1_frame(), "P_Layer1_Frame", GREY)
    for s, n in ((1, "R"), (-1, "L")):
        add(tt_motor(s), "R_Motor_" + n, YEL)
        w = cyl(WHEEL_D / 2, WHEEL_W, V(s * WHEEL_IN, 0, AXLE_Z), V(s, 0, 0))
        add(w, "R_Wheel_" + n, (0.05, 0.05, 0.05), 35)
        cap = magnet_cap()
        cap.translate(V(CAP_X, 0, AXLE_Z))
        add(cap if s > 0 else cap.mirror(V(0, 0, 0), V(1, 0, 0)), "P_MagnetCap_" + n, RED)
        add_parts("R_AS5600_" + n, as5600(s))
    hood = motor_hood()
    add(hood, "P_MotorHood_R", GREY)
    add(hood.mirror(V(0, 0, 0), V(1, 0, 0)), "P_MotorHood_L", GREY)
    plate = encoder_plate()
    add(plate, "P_EncoderPlate_R", GREY)
    add(plate.mirror(V(0, 0, 0), V(1, 0, 0)), "P_EncoderPlate_L", GREY)
    add(box(-BAT[0] / 2, BAT[0] / 2, -BAT[1] / 2, BAT[1] / 2, AXLE_Z - BAT[2] / 2, AXLE_Z + BAT[2] / 2),
        "R_Battery", BLUE, 30)
    add(layer2_deck(), "P_Layer2_PowerDeck", GREY)
    z2 = L2_Z + L2_T
    add_parts("R_BMS", placed(bms_3s(), at=V(-24, -17, z2)))
    add_parts("R_Buck", placed(lm2596(), 90, at=V(33.3, -16, z2 + 5.5)))          # on 5 mm standoffs
    add(box(-11, 11, -35, -5, z2, z2 + 10), "R_Charger_TBD", (0.6, 0.3, 0.8), 40)
    sw = kcd11()[0][1]                                    # bezel on the rear wall's outer face, rocker facing out
    sw.transformShape(Matrix(0, 1, 0, 20, 0, 0, -1, -L2_Y, -1, 0, 0, 72, 0, 0, 0, 1))
    add(sw, "R_KCD11_switch", (0.1, 0.1, 0.1))
    add(layer3_deck(), "P_Layer3_LogicDeck", GREY)
    zp = L3_Z + L3_T + 6
    add_parts("R_Perfboard", placed(perfboard(PERF[0], PERF[1]), at=V(0, 0, zp)))
    zb = zp + PERF[2]
    add_parts("R_ESP32S3", placed(devkitc_sockets(), at=V(0, -45, zb)))           # USB end at the rear window
    add_parts("R_ESP32S3", placed(devkitc(), at=V(0, -45, zb + 11)))
    add_parts("R_TB6612", placed(tb6612(), at=V(25.2, 20.16, zb)))
    add_parts("R_MPU6050", placed(gy521(), at=V(-33, -8, zb + 2.5)))
    add(layer4_top(), "P_Layer4_BoxTop", GREY)
    zt = L4_Z + L4_T
    add(box(-BOX[0] / 2, BOX[0] / 2, BOX_CY - BOX[1] / 2, BOX_CY + BOX[1] / 2, zt, zt + BOX[2]), "R_AspirinBox",
        (0.95, 0.97, 1.0))
    add(front_bumper(), "P_FrontBumper", GREY)
    for i, (x, yaw, _) in enumerate(IR_AIM):
        add_parts("R_IR%d" % i, placed(vs1838b(), yaw, at=V(x, IR_Y, IR_Z0)))
    for name, shape, rgb in draw_cables():
        add(shape, "W_" + name, rgb)
    doc.recompute()
    return doc


build()
