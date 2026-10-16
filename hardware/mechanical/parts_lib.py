"""Purchased-part models for build_robot.py (reference only, never printed).

Real STEP models are used where one with a usable licence exists (see ref/README.md). The rest are dimensioned stand-ins
built here from datasheet/seller dimensions: PCB, chips, headers, connectors. Each function returns a list of
(suffix, shape, colour) in the local frame its docstring describes. REF_DIR comes from build_robot.py.
"""
import FreeCAD as App
import Part
from FreeCAD import Vector as V

PCB_T, PITCH = 1.6, 2.54
C_PCB_BLK, C_PCB_RED, C_PCB_BLU, C_PCB_GRN = (0.08, 0.08, 0.1), (0.75, 0.1, 0.1), (0.1, 0.25, 0.7), (0.1, 0.45, 0.2)
C_METAL, C_PLASTIC, C_CHIP, C_COPPER = (0.75, 0.75, 0.78), (0.1, 0.1, 0.1), (0.15, 0.15, 0.15), (0.85, 0.5, 0.2)

_cache = {}


def ref_step(name):
    if name not in _cache:
        _cache[name] = Part.read(REF_DIR + "/ref/" + name)
    return _cache[name].copy()


def _b(x0, x1, y0, y1, z0, z1):
    return Part.makeBox(x1 - x0, y1 - y0, z1 - z0, V(x0, y0, z0))


def _compound(shapes):
    return Part.makeCompound(shapes)


def header_strip(n, x, y0, z0, h=2.5):
    """Plastic body of a 1 x n, 2.54 mm header along +Y, centred on x, starting at y0."""
    return _b(x - PITCH / 2, x + PITCH / 2, y0, y0 + n * PITCH, z0, z0 + h)


def devkitc():
    """ESP32-S3-DevKitC-1 (N8R2 clone, two USB-C). Espressif drawing: 62.74 mm long, pin rows 25.40 mm apart.
    Frame: X centred, Y = 0 at the USB end, Z = 0 at the PCB underside. Module: Espressif ESP32-S3-WROOM-1 STEP."""
    L, W = 62.74, 27.94
    pcb = _b(-W / 2, W / 2, 0, L, 0, PCB_T)
    module = ref_step("esp32s3_wroom1.step")                     # 18 x 25.5 x 3.1, antenna at +Y
    module.translate(V(-9.0, L - 25.5, PCB_T))
    usb = _compound([_b(x - 4.47, x + 4.47, -1.0, 6.35, PCB_T, PCB_T + 3.26) for x in (-7.0, 7.5)])
    parts = _compound([_b(-11.5, -8.5, 8, 11, PCB_T, PCB_T + 1.5), _b(8.5, 11.5, 8, 11, PCB_T, PCB_T + 1.5),   # BOOT, RST
                       _b(-7.5, -1.0, 12, 19, PCB_T, PCB_T + 1.6),                                         # LDO
                       _b(2.0, 7.0, 13, 18, PCB_T, PCB_T + 1.0)])                                          # USB-UART
    y0 = (L - 21 * PITCH) / 2 - PITCH / 2
    pins = _compound([header_strip(22, x, y0, -2.5) for x in (-12.7, 12.7)])
    return [("pcb", pcb, C_PCB_BLK), ("module", module, C_METAL), ("usb", usb, C_METAL), ("smd", parts, C_CHIP),
            ("pins", pins, C_PLASTIC)]


def devkitc_sockets():
    """Two 1 x 22 female headers (8.5 mm) on the perfboard. Frame as devkitc(), Z = 0 at the perfboard top."""
    y0 = (62.74 - 21 * PITCH) / 2 - PITCH / 2
    return [("sockets", _compound([header_strip(22, x, y0, 0, 8.5) for x in (-12.7, 12.7)]), C_PLASTIC)]


def tb6612():
    """TB6612FNG breakout, 20.32 mm square, 2 x 8 pins on opposite edges (SparkFun-style layout; clones match).
    Frame: X, Y centred, Z = 0 at the bottom of the header plastic (perfboard top)."""
    s, z = 20.32, 2.5
    pcb = _b(-s / 2, s / 2, -s / 2, s / 2, z, z + PCB_T)
    chip = _b(-3.9, 3.9, -2.65, 2.65, z + PCB_T, z + PCB_T + 1.5)
    caps = _compound([_b(x, x + 2.0, 5.5, 6.75, z + PCB_T, z + PCB_T + 1.0) for x in (-5.0, -1.0, 3.0)])
    pins = _compound([header_strip(8, x, -4 * PITCH, 0) for x in (-s / 2 + PITCH / 2, s / 2 - PITCH / 2)])
    return [("pcb", pcb, C_PCB_RED), ("chip", chip, C_CHIP), ("caps", caps, C_COPPER), ("pins", pins, C_PLASTIC)]


def gy521():
    """MPU6050 GY-521 board, from the SRA-VJTI STEP (MIT). Frame: board lying flat, components up, PCB underside at
    Z = 0, X from 0 to 15.56, Y from 0 to 20.26."""
    s = ref_step("sra_mpu6050.step")                              # board stands in XZ, components on +Y
    s.rotate(V(0, 0, 0), V(1, 0, 0), 90)                          # +Y -> +Z
    s.translate(V(15.56, 0, 1.0))
    pins = header_strip(8, 1.27, 0, -2.5)
    return [("board", s, C_PCB_BLU), ("pins", pins, C_PLASTIC)]


def slot_sensor():
    """LM393 slot-type speed sensor (FC-03 style): PCB 32 x 14, slot opto 12.4 x 6.3 x 11 with a 5 mm slot across X,
    right-angle 3-pin header on the +X edge (mirror for the left side). Frame: PCB X centred, opto centred on Y = 0 at
    the PCB's rear end, PCB top at Z = 0."""
    y0 = -3.15
    pcb = _b(-7, 7, y0, y0 + 32, -PCB_T, 0)
    opto = _b(-6.2, 6.2, -3.15, 3.15, 0, 3.5).fuse(_b(-6.2, -2.5, -3.15, 3.15, 3.5, 11)).fuse(
        _b(2.5, 6.2, -3.15, 3.15, 3.5, 11))
    ic = _b(-2.5, 2.5, 10, 14, 0, 1.5)
    hdr = _b(4.5, 7.0, 15.0, 15.0 + 3 * PITCH, 0, 2.5)          # right-angle header on the +X edge
    pins = _compound([_b(7.0, 13.0, y - 0.32, y + 0.32, 0.93, 1.57) for y in (16.27, 18.81, 21.35)])
    return [("pcb", pcb, C_PCB_BLU), ("opto", opto, C_PLASTIC), ("ic", ic, C_CHIP), ("hdr", hdr, C_PLASTIC),
            ("pins", pins, C_METAL)]


def bms_3s():
    """Generic 3S 10 A protection board (seller sizes 45 x 16 mm). Frame: X centred, Y from 0, PCB underside Z = 0."""
    pcb = _b(-8, 8, 0, 45, 0, PCB_T)
    fets = _compound([_b(-6.5, -1.5, y, y + 4, PCB_T, PCB_T + 1.6) for y in (6, 12, 18, 24)] +
                     [_b(1.5, 6.5, y, y + 4, PCB_T, PCB_T + 1.6) for y in (6, 12, 18, 24)])
    ic = _b(-2.5, 2.5, 33, 37, PCB_T, PCB_T + 1.2)
    pads = _compound([_b(x - 1.5, x + 1.5, 41, 44.5, PCB_T, PCB_T + 0.1) for x in (-6, -2, 2, 6)])
    return [("pcb", pcb, C_PCB_GRN), ("fets", fets, C_CHIP), ("ic", ic, C_CHIP), ("pads", pads, C_COPPER)]


def lm2596():
    """LM2596 buck module, Daxxn KiCad library STEP (MIT). Frame: 43.2 x 21 board, pins tips at Z = -5."""
    return [("module", ref_step("lm2596.step"), (0.15, 0.3, 0.75))]


def kcd11():
    """KCD11 rocker, newell/nixie-clock-esp32c3 STEP (MIT). Frame: bezel sits on Z = 0, rocker +Z, body -Z."""
    return [("switch", ref_step("kcd11.step"), C_PLASTIC)]


def vs1838b():
    """VS1838B 38 kHz receiver, RoboticsBrno STEP (MIT). Returned with the body centred on X/Y, body bottom at Z = 0,
    dome facing +Y, legs down."""
    s = ref_step("vs1838b.step")                                  # body X -0.56..5.64, Y -3.45..1.75, Z 4..11.1
    s.translate(V(-2.54, 0.85, -4.0))
    s.rotate(V(0, 0, 0), V(0, 0, 1), 180)                         # dome faced -Y
    return [("rx", s, C_PLASTIC)]


def perfboard(w, l):
    """Single-sided perfboard, 4 x Ø3 corner holes on (w - 4) x (l - 4). Frame: centred, underside Z = 0."""
    board = _b(-w / 2, w / 2, -l / 2, l / 2, 0, PCB_T)
    for sx in (1, -1):
        for sy in (1, -1):
            board = board.cut(Part.makeCylinder(1.6, 3, V(sx * (w / 2 - 2), sy * (l / 2 - 2), -1)))
    return [("board", board, (0.72, 0.55, 0.3))]


def placed(parts, rot_deg=0.0, axis=V(0, 0, 1), at=V(0, 0, 0)):
    out = []
    for name, shape, color in parts:
        s = shape.copy()
        if rot_deg:
            s.rotate(V(0, 0, 0), axis, rot_deg)
        s.translate(at)
        out.append((name, s, color))
    return out
