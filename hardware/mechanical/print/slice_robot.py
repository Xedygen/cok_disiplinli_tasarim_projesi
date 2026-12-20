"""Slice the robot STLs into Bambu Lab P1S .gcode.3mf files, one plate per job, numbered bottom to top.

Run: python3 slice_robot.py [job names...]      (python3 make_profiles.py first if the presets change)
Output: gcode/cdtp_<n>_<parts>.gcode.3mf  (print from the P1S SD card: model/ folder)
"""
import glob
import json
import os
import re
import shutil
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
STL = os.path.join(HERE, "..", "stl")
PRO = os.path.join(HERE, "profiles")
OUT = os.path.join(HERE, "gcode")
WORK = os.path.expanduser("~/.cache/cdtp-slice")   # the Bambu Studio flatpak can read $HOME but not /mnt

# (file name, process, [(stl, copies)]) - all black PLA, so plates are merged. Plate 1 = everything needed to build
# and wire the electronics (layer-1 frame with encoder discs/spacers, power deck, logic deck); plate 2 = covers:
# motor hoods, box top, docking bumper.
JOBS = [
    ("cdtp_1_frame_discs_x2_spacers_x2_layer2_layer3", "cdtp_decks",
     [("layer1-frame", 1), ("encoder-disc", 2), ("encoder-spacer", 2), ("layer2-power-deck", 1),
      ("layer3-logic-deck", 1)]),
    ("cdtp_2_motor_hoods_x2_box_top_front_bumper", "cdtp_decks",
     [("motor-hood-right", 1), ("motor-hood-left", 1), ("layer4-box-top", 1), ("front-bumper", 1)]),
    # charging station (build_station.py): six flat panels on one plate
    ("cdtp_3_station_panels_x6", "cdtp_decks",
     [("station-base", 1), ("station-front", 1), ("station-side-right", 1), ("station-side-left", 1),
      ("station-back", 1), ("station-top", 1)]),
]


def stage():
    """Copy STLs and presets into WORK so the sandboxed slicer can read them."""
    shutil.rmtree(WORK, ignore_errors=True)
    shutil.copytree(STL, os.path.join(WORK, "stl"))
    shutil.copytree(PRO, os.path.join(WORK, "profiles"))


def run(name, process, items):
    tmp = os.path.join(WORK, "_tmp")
    shutil.rmtree(tmp, ignore_errors=True)
    os.makedirs(tmp)
    os.makedirs(OUT, exist_ok=True)
    pro = os.path.join(WORK, "profiles")
    models = [os.path.join(WORK, "stl", stl + ".stl") for stl, n in items for _ in range(n)]
    cmd = ["flatpak", "run", "--command=bambu-studio", "com.bambulab.BambuStudio", "--slice", "0", "--arrange", "1", "--allow-rotations",
           "--orient", "0", "--load-settings", os.path.join(pro, "P1S 0.4 cdtp.json") + ";" +
           os.path.join(pro, process + ".json"), "--load-filaments", os.path.join(pro, "PLA Tough cdtp.json"),
           "--outputdir", tmp, "--export-3mf", name + ".gcode.3mf"] + models
    subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=3600)
    try:
        res = json.load(open(os.path.join(tmp, "result.json")))
    except (OSError, ValueError):
        return "%s: FAILED - no result.json from Bambu Studio" % name
    if res.get("return_code") != 0:
        return "%s: FAILED - %s" % (name, res.get("error_string"))
    grams = 0.0
    for g in glob.glob(os.path.join(tmp, "plate_*.gcode")):
        m = re.search(r"total filament weight \[g\] : ([\d.]+)", open(g, errors="ignore").read(20000))
        grams += float(m.group(1)) if m else 0.0
    shutil.move(os.path.join(tmp, name + ".gcode.3mf"), os.path.join(OUT, name + ".gcode.3mf"))
    shutil.rmtree(tmp)
    plates = res["sliced_plates"]
    hours = sum(p["total_predication"] for p in plates) / 3600.0
    warn = sorted({p["warning_message"] for p in plates if p.get("warning_message")})
    return "%s: %d plate(s), %.1f h, %.0f g%s" % (name, len(plates), hours, grams,
                                                  ("  WARNING: " + " | ".join(warn)) if warn else "")


if __name__ == "__main__":
    only = sys.argv[1:]
    stage()
    for job in JOBS:
        if not only or job[0] in only:
            print(run(*job), flush=True)
