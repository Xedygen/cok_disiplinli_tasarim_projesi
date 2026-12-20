"""Fit check: the docked robot (CDTP_Robot) against the charging station (CDTP_Station). Run after build_station.py.

The robot is tilted forward about the axle until it first touches the tower (that is where it rests once it cuts
its motors). Reports the rest angle, pin compression, whether each pin lands on its pad, and clearances.
"""
import math

import FreeCAD as App
import Part
from FreeCAD import Vector as V

rob = App.getDocument("CDTP_Robot")
sta = App.getDocument("CDTP_Station")
tower = Part.makeCompound([o.Shape for o in sta.Objects if o.Name.startswith("S_")])
body = [o for o in rob.Objects if o.Shape.Volume > 0 and not o.Name.startswith("R_Wheel")
        and o.Shape.BoundBox.YMax > 20]                    # only the front half can reach the tower


def tilted(shape, deg):
    s = shape.copy()
    s.rotate(V(0, 0, AXLE_Z), V(1, 0, 0), -deg)              # negative about +X = top moves toward +Y
    return s


def touching(deg):
    for o in body:
        s = tilted(o.Shape, deg)
        if s.BoundBox.intersect(tower.BoundBox) and s.common(tower).Volume > 0.01:
            return o.Name
    return None


hit0 = touching(0.0)
print("upright robot touches the tower:", hit0 or "no (good)")
lo, hi = 0.0, 15.0
for _ in range(14):
    mid = (lo + hi) / 2
    lo, hi = (lo, mid) if touching(mid) else (mid, hi)
rest = lo
print("robot rests against the tower at %.2f deg forward lean, first contact: %s" % (rest, touching(hi)))

a = math.radians(rest)
pad_face = PAD_FACE_Y + (PAD_Z - AXLE_Z) * math.sin(a)
pad_z = AXLE_Z + (PAD_Z - AXLE_Z) * math.cos(a) - 0.0
for x, name in zip(PAD_X, ("+V", "detect", "GND")):
    protrude = DETECT_PROTRUDE if x == 0 else PIN_PROTRUDE
    tip = FACE_Y - protrude
    comp = pad_face - tip
    ok = 0 < comp <= POGO_TRAVEL
    print("  %-6s pin: compressed %.2f mm of %.1f (%s), lands at pad height %.1f (pad 90-110 at rest: %.1f-%.1f)"
          % (name, comp, POGO_TRAVEL, "OK" if ok else "CHECK", PAD_Z, pad_z - 10, pad_z + 10))
print("  first contact while driving in upright: power pins at Y %.1f, detect at Y %.1f (pads at %.1f)"
      % (FACE_Y - PIN_PROTRUDE, FACE_Y - DETECT_PROTRUDE, PAD_FACE_Y))

head = [o for o in body if o.Name.startswith("R_IR") or o.Name == "P_FrontBumper"]
gap = min(tilted(o.Shape, rest).distToShape(tower)[0] for o in head if not o.Name == "P_FrontBumper")
print("IR receivers to tower at rest: %.1f mm" % gap)
clash = [o.Name for o in body if o.Shape.common(tower).Volume > 0.01]
print("upright clashes with station:", clash or "none")
