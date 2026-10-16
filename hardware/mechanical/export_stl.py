"""Export printable parts as STLs in print orientation (run in FreeCAD after build_robot.py).

Each part is rotated so it sits on the face the README's print table names, then centred on X/Y with Z = 0 on the bed.
"""
import os

import FreeCAD as App
import Mesh
from FreeCAD import Vector as V

OUT = "/home/xedygen/snap/freecad/common/cdtp/out"

# object -> (file name, [(axis, degrees), ...] applied in order)
PARTS = {
    "P_Layer1_Frame": ("layer1-frame", []),                                # tray down, as modelled
    "P_EncoderDisc_R": ("encoder-disc", [(V(0, 1, 0), 90)]),               # flat, hub up
    "P_EncoderSpacer_R": ("encoder-spacer", []),
    # hoods lie on the face that sits against the frame wall (the flange sticks up past the top plate)
    "P_MotorHood_R": ("motor-hood-right", [(V(0, 1, 0), -90)]),
    "P_MotorHood_L": ("motor-hood-left", [(V(0, 1, 0), 90)]),
    "P_Layer2_PowerDeck": ("layer2-power-deck", []),                       # deck down, walls up
    "P_Layer3_LogicDeck": ("layer3-logic-deck", []),
    "P_Layer4_BoxTop": ("layer4-box-top", []),
    "P_FrontBumper": ("front-bumper", []),                                 # upright, tree supports
}


def oriented(shape, rotations):
    s = shape.copy()
    for axis, deg in rotations:
        s.rotate(V(0, 0, 0), axis, deg)
    bb = s.BoundBox
    s.translate(V(-bb.Center.x, -bb.Center.y, -bb.ZMin))
    return s


def export(doc_name="CDTP_Robot"):
    doc = App.getDocument(doc_name)
    os.makedirs(OUT, exist_ok=True)
    for obj, (name, rot) in PARTS.items():
        s = oriented(doc.getObject(obj).Shape, rot)
        Mesh.Mesh(s.tessellate(0.05)).write(os.path.join(OUT, name + ".stl"))
        bb = s.BoundBox
        print("%-20s %5.1f x %5.1f x %5.1f mm" % (name, bb.XLength, bb.YLength, bb.ZLength))


export()
