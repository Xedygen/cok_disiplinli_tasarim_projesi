# Handoff: 3S BMS added to the robot power chain (2026-11-13)

Status: the design decision is made and the Pin Map artifact is updated (version 8).
Nothing in the repo or the report .docx has been edited yet. Nothing committed.

Pin Map artifact: https://claude.ai/artifact/LZpPYVAhChu9339dJURiUW
(step 1 power panel, the "Battery charging and docking" section, protections table, parts list)

## 1. Design changes (robot side)

Power chain, in order:

```
LiPo 3S 850 mAh ─XT60─ BMS B+/B−
LiPo balance lead ─JST-XH Y-splitter─┬─ BMS balance input
                                     └─ LiPo alarm (buzzer)
BMS P+ ─ 3 A time-lag fuse ─┬─ KCD11 switch ─ 12.6 V bus (Matek mBEC12S IN, TB6612 VM, 100k/22k divider)
                            └─ charger OUT+ (joins between fuse and switch)
BMS P− = robot GND: BEC G, TB6612 power GND, charger OUT−, dock GND pad, detect pull path
```

- Every ground goes to **BMS P−**, never battery −. Only the BMS B− pad and the balance lead touch battery −.
  A wire on battery − bypasses the BMS.
- BMS to buy: 3S, with balancing (about 40-60 mA bleed above about 4.2 V), **10 A continuous or more**
  (motor stall surges must not trip it and drop the robot), **common-port**. On a split-port board,
  charger OUT− goes to the C− pad instead of P−.
- BMS cut-offs: over-charge about 4.25-4.3 V/cell, over-discharge about 2.5-2.8 V/cell. The over-discharge cut
  is too deep for LiPo health, so the **alarm stays** as the early warning (set it to about 3.5 V/cell).
- A BMS trip switches the robot off and it falls. After a trip, docking (charger voltage on P+/P−) wakes the BMS.
- Charger CV goes back to **12.6 V** (4.20 V/cell), 0.5 A. The old 12.45 V margin and the "balance-charge off the
  robot every few charges" routine are dropped; bench balance charging only if the cells drift more than 0.1 V.
- New parts: 3S BMS, JST-XH 4-pin balance Y-splitter.

Unchanged: SS34 on the dock +V input, 4.7 kΩ on GPIO21 detect, GPIO18 left free (XL4015 charger, no STAT pin),
GPIO1 VBAT divider (100k/22k), the whole 555 station (15 V adapter, 0.75 A polyfuse, LM7805,
U1 68k/82k/10 nF ≈ 830 Hz gate, U2 15k/12k + 10k trimmer/1 nF 38 kHz carrier, BC337, 330 Ω, 3 IR LEDs).

## 2. Report fixes (`docs/CDTP_Ara_Rapor_Yonetim_Plani_v2.docx`)

The report already describes a BMS. Only these small fixes are needed (paragraph numbers from a text extract
of the docx; find them by the quoted text):

1. **Genel çalışma prensibi (Şekil 1 enerji yolu).** Current:
   "Enerji, 3S LiPo → BMS → ana anahtar → sürücü ve 5 V BEC yolunu izler"
   Change to: "Enerji, 3S LiPo → BMS → 3 A sigorta → ana anahtar → sürücü ve 5 V BEC yolunu izler".
   If Şekil 1 itself shows the energy path, add the fuse block there too.
2. **Takvim paragrafı (kalan parçalar).** Current:
   "Kalan şarj ve istasyon parçaları (şarj modülü, pogo pim, IR alıcı-verici, istasyon adaptörü)"
   Change to: "Kalan şarj ve istasyon parçaları (3S BMS, şarj modülü, pogo pim, IR alıcı-verici, istasyon adaptörü)".
3. **Tedarik süresi tablosu.** Current: "Sigorta, şarj mod.: 1–2 hafta"
   Change to: "BMS, sigorta, şarj mod.: 1–2 hafta". Also check the "Kısmen mevcut" status still holds for that row.
4. **Hata ve güvenlik durumları (v)** (optional). Current: "...kısa devreye karşı BMS ve motor hattı sigortası;"
   Change to: "...kısa devreye karşı dengelemeli BMS ve motor hattı sigortası; LiPo alarmı düşük hücre gerilimini BMS kesmesinden önce bildirir;".
5. **Telemetry rate conflict, owner must decide.** Most of the report says 1 Hz (kapsam, gereksinim, K4, uygulama),
   but the haberleşme paragraph says "JSON telemetri UDP yayınıyla 5 Hz gönderilir" and a table cell says
   "5 Hz (şart ≥ 1 Hz)". Either keep 5 Hz and word it as "5 Hz gönderilir (şart ≥ 1 Hz)" everywhere it is
   described as the design value, or change those two places to 1 Hz.

## 3. Open items

- Pick the BMS board (spec above) and the charger module: XL4015 CC/CV buck chosen (CV set to 12.6 V,
  CC set to 0.5 A, accepts 15 V in; no STAT pin and no safety timer, so the BMS overcharge cut is the backstop).
- Decide 1 Hz vs 5 Hz telemetry (report fix 5).
- Tune U2 to 38 kHz with the 10k trimmer on the bench (scope or a VS1838B test).
- Check the repo docs against section 1. They already mention a BMS (`docs/requirements.md` R-SAF-2,
  `docs/safety.md`, `docs/architecture.md` D6, `hardware/electrical/wiring.md`, `hardware/mechanical/README.md`
  layer 2, `docs/test-plan.md`) but were not re-checked for: grounds on P− not battery −, charger OUT+ after the
  fuse, 12.6 V CV, alarm on a Y-splitter, BMS 10 A rating.
- First power-up check: before connecting the BEC and driver, confirm with a meter that no black wire lands
  on battery −, and that P+ to P− reads pack voltage. Some BMS boards stay off on first connection until
  the charger is applied briefly; if P+ reads 0 V, try that before suspecting the wiring.
