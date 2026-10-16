"""Checks for the CDTP_Robot model built by build_robot.py. Run inside FreeCAD after the build.

Prints part clashes, tip angle before non-wheel floor contact, estimated centre of mass and fall time constant.
"""
import itertools
import math
import FreeCAD as App
from FreeCAD import Vector as V

PLA = 1.24e-3 * 0.55                  # g/mm3 at roughly 3 walls + 20 % infill
MASS_G = {"R_Motor_R": 29, "R_Motor_L": 29, "R_Battery": 71, "R_AspirinBox": 25, "R_ESP32S3_pcb": 10,
          "R_Perfboard_board": 15, "R_TB6612_pcb": 3, "R_MPU6050_board": 3, "R_BMS_pcb": 8, "R_Buck_module": 12,
          "R_Charger_TBD": 10, "R_SlotSensor_R_pcb": 3, "R_SlotSensor_L_pcb": 3, "R_KCD11_switch": 5}
AXLE_Z = 32.5


def com(shape):
    vol = sum(s.Volume for s in shape.Solids)
    return sum((s.CenterOfMass * s.Volume for s in shape.Solids), V(0, 0, 0)) * (1 / vol)


def check(doc_name="CDTP_Robot"):
    doc = App.getDocument(doc_name)
    objs = [o for o in doc.Objects if o.Shape.Volume > 0]

    def group(n):
        return n.rsplit("_", 1)[0] if n.startswith("R_") and n.count("_") >= 2 else n

    clashes = []
    for a, b in itertools.combinations(objs, 2):
        if {a.Name[:7], b.Name[:7]} == {"R_Motor", "R_Wheel"}:
            continue                                      # shaft inside the hub, intended
        if group(a.Name) == group(b.Name):
            continue                                      # sub-parts of one purchased part touch by design
        if a.Name[:2] == "W_" and b.Name[:2] != "P_" or b.Name[:2] == "W_" and a.Name[:2] != "P_":
            continue                                      # cables end on connectors and run in bundles
        if a.Shape.BoundBox.intersect(b.Shape.BoundBox):
            v = a.Shape.common(b.Shape).Volume
            if v > 0.05:
                clashes.append((a.Name, b.Name, round(v, 2)))
    print("clashes:", clashes or "none")

    pts = [p for o in objs if not o.Name.startswith("R_Wheel") for p in o.Shape.tessellate(0.5)[0]]

    def tip(sign):
        for a10 in range(900):
            a = math.radians(sign * a10 / 10)
            if min(AXLE_Z + p.y * math.sin(a) + (p.z - AXLE_Z) * math.cos(a) for p in pts) <= 0:
                return a10 / 10
    print("tip before floor contact: front %.1f deg, rear %.1f deg" % (tip(-1), tip(1)))

    tot, mom, inertia = 0.0, V(0, 0, 0), 0.0
    for o in objs:
        if o.Name.startswith("R_Wheel") or o.Name.startswith("W_"):
            continue
        m = MASS_G.get(o.Name, o.Shape.Volume * PLA if o.Name.startswith("P_") else 0)
        if m:
            c = com(o.Shape)
            tot += m
            mom += c * m
            inertia += m * (c.y ** 2 + (c.z - AXLE_Z) ** 2)   # point-mass pitch inertia about the axle
    cm = mom * (1 / tot)
    h = cm.z - AXLE_Z
    l_eff = inertia / (tot * h)                           # equivalent simple-pendulum length
    print("body ~%.0f g, CoM x=%.1f y=%.1f z=%.1f (%.1f mm above axle)" % (tot, cm.x, cm.y, cm.z, h))
    print("static lean %.1f deg; fall time constant sqrt(L/g) = %.0f ms (L_eff %.0f mm)"
          % (math.degrees(math.atan2(cm.y, h)), 1000 * math.sqrt(l_eff / 1000 / 9.81), l_eff))
    for o in objs:
        if o.Name.startswith("P_"):
            bb = o.Shape.BoundBox
            print("  %-20s %5.1f x %5.1f x %5.1f mm %5.1f cm3" % (o.Name, bb.XLength, bb.YLength, bb.ZLength,
                                                                o.Shape.Volume / 1000))
    return cm


check()
