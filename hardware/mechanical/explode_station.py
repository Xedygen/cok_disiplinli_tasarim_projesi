"""Exploded view of CDTP_Station (run after build_station.py). Builds a separate document."""
import FreeCAD as App
from FreeCAD import Vector as V

SRC, DST = "CDTP_Station", "CDTP_Station_Exploded"

# (name prefix, offset). X offsets are mirrored for left (_L) parts.
OFFSETS = [
    ("S_SideWall", V(70, 0, 0)),         # side walls come off sideways
    ("SR_DCJack", V(70, 0, 0)),          # jack stays in the right wall
    ("S_Top", V(0, 0, 60)),              # top lifts off
    ("SR_PowerLed", V(0, 0, 30)),        # power LED pulled up out of the top
    ("SR_IRLed", V(0, -30, 0)),          # IR LEDs pulled out of the front
    ("S_Back", V(0, 70, 0)),             # back panel comes off with the board on it
    ("SR_Perfboard", V(0, 70, 0)),
    ("S_Base", V(0, 0, -40)),            # base drops away
    ("SR_Pogo", V(0, -60, 0)),           # pins pulled out of the front face
]


def explode():
    src = App.getDocument(SRC)
    if DST in App.listDocuments():
        App.closeDocument(DST)
    dst = App.newDocument(DST)
    for o in src.Objects:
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
