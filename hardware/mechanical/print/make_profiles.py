"""Write fully expanded Bambu Studio presets for the robot parts: P1S, 0.4 nozzle, PLA Tough, textured PEI plate.

The Bambu Studio CLI does not resolve 'inherits' against the system presets, so each preset is expanded from the
system profiles, keeping the parent name in 'inherits' so the printer/process compatibility check passes.
Run: python3 make_profiles.py   (reads the presets from the Bambu Studio flatpak)
"""
import glob
import json
import os

SYSTEM = "/var/lib/flatpak/app/com.bambulab.BambuStudio/current/active/files/share/BambuStudio/profiles/BBL"
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "profiles")
PRINTER = "Bambu Lab P1S 0.4 nozzle"
MACHINE = "P1S 0.4 cdtp"
BED = "Textured PEI Plate"


def index(kind):
    idx = {}
    for f in glob.glob(os.path.join(SYSTEM, kind, "*.json")):
        try:
            d = json.load(open(f))
        except (OSError, ValueError):
            continue
        if "name" in d:
            idx[d["name"]] = d
    return idx


def resolve(idx, name):
    d = dict(idx[name])
    if d.get("inherits"):
        base = resolve(idx, d["inherits"])
        base.update(d)
        d = base
    return d


def write(kind, name, parent, overrides=None):
    d = resolve(index(kind), parent)
    d.update({"name": name, "inherits": parent, "from": "User", "instantiation": "true"})
    key = {"machine": "printer_settings_id", "process": "print_settings_id", "filament": "filament_settings_id"}[kind]
    d[key] = [name] if kind == "filament" else name
    if kind != "machine":
        d["compatible_printers"] = [PRINTER, MACHINE]
        d["compatible_printers_condition"] = ""
    d.update(overrides or {})
    with open(os.path.join(OUT, name + ".json"), "w") as f:
        json.dump(d, f, indent=1)


os.makedirs(OUT, exist_ok=True)
write("machine", MACHINE, PRINTER, {"curr_bed_type": BED})
write("filament", "PLA Tough cdtp", "Bambu PLA Tough @BBL X1C")

# 0.20 mm layers, 3 walls, 20 % gyroid (mechanical README). Decks carry screws in thin posts: 4 walls there.
common = {"wall_loops": "3", "sparse_infill_density": "20%", "sparse_infill_pattern": "gyroid",
          "top_shell_layers": "5", "bottom_shell_layers": "4", "curr_bed_type": BED, "enable_prime_tower": "0"}
# Supports on for every plate (user, 2026-10-16): tree(auto) only builds them where the slicer finds an overhang.
tree = {"enable_support": "1", "support_type": "tree(auto)", "support_on_build_plate_only": "0",
        "support_threshold_angle": "40"}
PROCESSES = {
    "cdtp_plain": {},
    "cdtp_decks": {"wall_loops": "4"},
    "cdtp_tree": {},
    "cdtp_solid": {"wall_loops": "4", "sparse_infill_density": "100%", "sparse_infill_pattern": "zig-zag"},
}
for name, extra in PROCESSES.items():
    write("process", name, "0.20mm Standard @BBL X1C", {**common, **tree, **extra})
print("profiles written to", OUT)
