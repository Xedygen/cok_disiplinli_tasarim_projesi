"""Cable runs for the robot model and the wiring table (hardware/electrical/wiring.md).

Each run is a polyline through the deck cable slots. Points are world mm (build_robot.py frame). The same list feeds the
3D cables (draw_cables) and the table (markdown_table), so the drawing and the document cannot drift apart.
Runs from build_robot.py with FreeCAD; `python3 wiring.py` on the host prints the table.
"""

# colour code
RED, BLACK, ORANGE, YELLOW, GREEN, BLUE, WHITE, PURPLE = "red", "black", "orange", "yellow", "green", "blue", "white", "purple"
RGB = {RED: (0.85, 0.1, 0.1), BLACK: (0.05, 0.05, 0.05), ORANGE: (1.0, 0.5, 0.0), YELLOW: (0.95, 0.85, 0.1),
       GREEN: (0.1, 0.7, 0.2), BLUE: (0.15, 0.35, 0.95), WHITE: (0.95, 0.95, 0.95), PURPLE: (0.55, 0.2, 0.75)}

# name, colour, bundle radius mm, from, to, signal, points
RUNS = [
    ("battery_main", RED, 1.6, "Battery XT60", "BMS B+ / B-", "12.6 V pack, 18 AWG pair",
     [(0, -33, 40), (-5, -43, 40), (-5, -43, 70), (-24, -20, 70), (-24, 25.5, 62.5)]),
    ("battery_balance", WHITE, 1.4, "Battery balance lead (JST-XH 4)", "BMS B-, B1, B2, B+", "cell taps",
     [(3, -33, 38), (1, -45, 38), (1, -45, 72), (-28, -20, 72), (-28, 25.5, 63)]),
    ("bms_to_switch", RED, 1.2, "BMS P+", "KCD11 rocker", "switched supply, 18 AWG",
     [(-18, 25.5, 62.5), (-18, 20, 72), (0, -20, 72), (20, -32, 72)]),
    ("switch_to_buck", RED, 1.2, "KCD11 rocker", "LM2596 IN+ and TB6612 VM", "12.6 V bus",
     [(22, -32, 70), (22, -18, 67.5)]),
    ("vm_to_driver", RED, 1.0, "12.6 V bus", "TB6612 VM", "motor supply, 22 AWG",
     [(24, -32, 74), (24, -40, 85), (9, -44, 85), (9, -44, 101), (9, -46, 101), (9, -46, 112),
      (34.1, -46, 112), (34.1, 28, 112)]),
    ("buck_5v", ORANGE, 1.0, "LM2596 OUT (set to 5.0 V)", "ESP32-S3 5V pin", "5 V logic supply",
     [(14, 27.5, 66), (14, 42, 75), (14, 42, 101), (-12.7, -38, 101)]),
    ("motor_left", BLACK, 1.5, "Left TT motor", "TB6612 A01 / A02", "motor pair",
     [(-32.7, -52, 40), (-32.7, -52, 50.5), (-34.5, -36, 50.5), (-34.5, -36, 85), (-8, -44, 85), (-8, -44, 101),
      (-8, -45.8, 101), (-8, -45.8, 111), (33.8, -45.8, 111), (33.8, 12, 111)]),
    ("motor_right", BLACK, 1.5, "Right TT motor", "TB6612 B01 / B02", "motor pair",
     [(32.7, -52, 40), (32.7, -52, 50.5), (34.5, -36, 50.5), (34.5, -36, 85), (6, -44, 85), (6, -44, 101),
      (6, -46.2, 101), (6, -46.2, 110), (33, -46.2, 110), (33, 16, 110)]),
    ("encoder_left", GREEN, 1.0, "Left AS5600 (VCC, GND, SDA, SCL)", "ESP32 3V3, GND, GPIO10 / GPIO11 (Wire1)", "encoder",
     [(-85.6, 0.0, 38.0), (-85.6, 0.0, 52.0), (-85.6, 41.0, 52.0), (-32.1, 41.0, 52.0), (-32.1, 40, 50.5), (-17, 42, 50.5), (-17, 42, 101),
      (-12.7, 12, 101)]),
    ("encoder_right", GREEN, 1.0, "Right AS5600 (VCC, GND, SDA, SCL)", "ESP32 3V3, GND, GPIO8 / GPIO9 (Wire, with the MPU6050)", "encoder",
     [(85.6, 0.0, 38.0), (85.6, 0.0, 52.0), (85.6, 41.0, 52.0), (32.1, 41.0, 52.0), (32.1, 40, 50.5), (17, 42, 50.5), (17, 42, 101),
      (12.7, 12, 101)]),
    ("dock_plus", RED, 1.0, "Bumper pad +V (left)", "Charger IN+ (through Schottky)", "station DC",
     [(-22, 53, 100), (-22, 49, 100), (-15, 42, 99), (-15, 42, 75), (-4, -4, 69)]),
    ("dock_gnd", BLACK, 1.0, "Bumper pad GND (right)", "Charger IN-", "station GND",
     [(22, 53, 100), (22, 49, 100), (20.5, 42, 99), (20.5, 42, 75), (4, -4, 69)]),
    ("dock_detect", YELLOW, 0.7, "Bumper pad detect (centre)", "ESP32 GPIO21 (pull-up)", "low = docked",
     [(0, 53, 100), (0, 47, 101), (3, -10, 101)]),
    ("charger_out", RED, 1.2, "Charger OUT", "BMS P+ / P-", "12.6 V CC/CV charge",
     [(-11, -20, 64), (-16, -20, 66), (-16, 20, 66), (-16, 25.5, 62)]),
    ("charger_stat", YELLOW, 0.7, "Charger STAT", "ESP32 GPIO18 + charge LED", "charging flag",
     [(0, -35, 66), (-5, -44, 80), (-5, -44, 101), (-10, -30, 101)]),
    ("ir_receivers", PURPLE, 1.2, "3 x VS1838B (VCC, GND, OUT)", "ESP32 3V3, GND, GPIO12/13/14", "38 kHz beacon",
     [(18, 59, 138.3), (-18, 59, 138.3), (0, 59, 138.3), (0, 53.5, 138.3), (0, 53.5, 125), (0, 47, 125), (0, 47, 101),
      (5, 0, 101)]),
    ("charge_led", RED, 0.6, "Charge LED (5 mm)", "Charger STAT (hardware, R-C-6)", "indicator",
     [(-26, 59, 138.3), (-18, 59, 138.3)]),
    ("i2c_mpu", BLUE, 0.7, "MPU6050 VCC, GND, SDA, SCL", "ESP32 3V3, GND, GPIO8, GPIO9", "I2C",
     [(-31.7, 2, 107), (-24, 2, 112), (-14, -5, 112)]),
    ("driver_ctrl", YELLOW, 0.9, "TB6612 PWMA AIN1 AIN2 PWMB BIN1 BIN2 STBY VCC", "ESP32 GPIO4-7, 15-17, 3V3",
     "motor control", [(16.3, 20, 111), (14.5, 10, 116), (13.5, -10, 116)]),
    ("vbat_sense", ORANGE, 0.6, "12.6 V bus (100k/22k divider)", "ESP32 GPIO1", "battery voltage",
     [(26, -32, 76), (26, -40, 86), (10, -43, 86), (10, -43, 101), (-12.7, -30, 101)]),
]


def markdown_table():
    rows = ["| Cable | Colour | From | To | Signal |", "|---|---|---|---|---|"]
    rows += ["| %s | %s | %s | %s | %s |" % (n, c, f, t, s) for n, c, _, f, t, s, _ in RUNS]
    return "\n".join(rows)


def draw_cables():
    """[(name, shape, rgb)]: tubes along each run, spheres at the bends."""
    import Part
    from FreeCAD import Vector as V
    out = []
    for name, colour, r, _, _, _, pts in RUNS:
        pv = [V(*p) for p in pts]
        solids = [Part.makeSphere(r, p) for p in pv]
        for a, b in zip(pv, pv[1:]):
            if (b - a).Length > 1e-6:
                solids.append(Part.makeCylinder(r, (b - a).Length, a, b - a))
        out.append((name, Part.makeCompound(solids), RGB[colour]))
    return out


if __name__ == "__main__":
    print(markdown_table())
