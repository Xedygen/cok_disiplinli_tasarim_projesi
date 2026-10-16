"""Exploded view of CDTP_Robot (run after build_robot.py). Builds a separate document so the assembly stays intact."""
import FreeCAD as App
from FreeCAD import Vector as V

SRC, DST = "CDTP_Robot", "CDTP_Robot_Exploded"

# (name prefix, offset). X offsets are mirrored for left (_L) parts.
OFFSETS = [
    ("R_Wheel", V(95, 0, 0)), ("P_MotorHood", V(45, 0, 45)), ("R_Motor", V(45, 0, 0)),
    ("P_EncoderDisc", V(18, 0, -55)), ("P_EncoderSpacer", V(0, 0, -75)), ("R_SlotSensor", V(0, 0, -95)),
    ("R_Battery", V(0, -120, 0)),
    ("P_Layer2", V(0, 0, 70)), ("R_BMS", V(0, 0, 100)), ("R_Buck", V(0, 0, 100)), ("R_Charger", V(0, 0, 100)),
    ("R_KCD11", V(0, -40, 70)),
    ("P_Layer3", V(0, 0, 150)), ("R_Perfboard", V(0, 0, 185)),
    ("R_ESP32S3_sockets", V(0, 0, 200)), ("R_ESP32", V(0, 0, 230)), ("R_TB6612", V(0, 0, 215)),
    ("R_MPU6050", V(0, 0, 215)),
    ("P_Layer4", V(0, 0, 265)), ("R_AspirinBox", V(0, 0, 310)), ("P_FrontBumper", V(0, 70, 265)),
    ("R_IR", V(0, 70, 290)),
]
SKIP = ("W_",)                        # cables only make sense assembled


def explode():
    src = App.getDocument(SRC)
    if DST in App.listDocuments():
        App.closeDocument(DST)
    dst = App.newDocument(DST)
    for o in src.Objects:
        if o.Name.startswith(SKIP):
            continue
        off = next((v for p, v in OFFSETS if o.Name.startswith(p)), V(0, 0, 0))
        if o.Name.endswith("_L"):
            off = V(-off.x, off.y, off.z)
        s = o.Shape.copy()
        s.translate(off)
        n = dst.addObject("Part::Feature", o.Name)
        n.Shape = s
        if App.GuiUp:
            n.ViewObject.ShapeColor = o.ViewObject.ShapeColor
            n.ViewObject.Transparency = o.ViewObject.Transparency
    dst.recompute()
    return dst


explode()
