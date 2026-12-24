// ÇDTP balancing robot. Control runs on core 1 (robot.cpp); telemetry and the Serial console on core 0 (console.cpp).
#include <Arduino.h>
#include <Preferences.h>
#include <Wire.h>
#include <esp_core_dump.h>
#include <esp_system.h>

#include "config.h"
#include "console.h"
#include "drive.h"
#include "imu.h"
#include "link.h"
#include "robot.h"

int g_reset_reason = 0;      // also streamed to the dashboard, so a reset on battery shows up in its log
uint32_t g_brownouts = 0;
char g_crash[200] = "";     // last panic from the flash core dump, streamed so a crash on battery can be decoded

// The panic handler saves a core dump to flash; read its PC and backtrace (decode with addr2line on firmware.elf).
void read_crash() {
    esp_core_dump_summary_t c;
    if (esp_core_dump_get_summary(&c) != ESP_OK) return;
    int n = snprintf(g_crash, sizeof g_crash, "{\"crash\":\"%s\",\"pc\":\"0x%08lx\",\"cause\":%lu,\"vaddr\":\"0x%08lx\",\"bt\":\"",
                     c.exc_task, (unsigned long)c.exc_pc, (unsigned long)c.ex_info.exc_cause,
                     (unsigned long)c.ex_info.exc_vaddr);
    for (uint32_t i = 0; i < c.exc_bt_info.depth && n < (int)sizeof g_crash - 16; i++)
        n += snprintf(g_crash + n, sizeof g_crash - n, "0x%08lx ", (unsigned long)c.exc_bt_info.bt[i]);
    snprintf(g_crash + n, sizeof g_crash - n, "\"}");
    Serial.printf("robot: last crash %s\n", g_crash);
}

namespace {
int missing = 0;   // self-check problems found at boot

void problem(const char *what) {
    Serial.printf("check: MISSING %s\n", what);
    missing++;
}

// Brownout resets are counted in flash: a robot that resets on battery shows the count at the next USB boot.
void report_reset() {
    esp_reset_reason_t r = esp_reset_reason();
    Preferences p;
    p.begin("boot", false);
    uint32_t brownouts = p.getUInt("brownout", 0) + (r == ESP_RST_BROWNOUT);
    if (r == ESP_RST_BROWNOUT) p.putUInt("brownout", brownouts);
    p.end();
    g_reset_reason = (int)r;
    g_brownouts = brownouts;
    Serial.printf("robot: reset reason %d%s, brownout resets so far %lu\n", (int)r,
                  r == ESP_RST_BROWNOUT ? " (BROWNOUT: supply sagged)" : "", (unsigned long)brownouts);
}

// A digital input that follows both internal pulls has nothing driving it: the sensor is not connected.
// ponytail: a receiver whose own pull-up is weaker than the ESP pull-down (~45k) also reads as floating.
bool floating(int pin) {
    pinMode(pin, INPUT_PULLDOWN);
    delayMicroseconds(500);
    bool low = digitalRead(pin) == LOW;
    pinMode(pin, INPUT_PULLUP);
    delayMicroseconds(500);
    return low && digitalRead(pin) == HIGH;
}

// Runs before drive_begin/robot_begin, which set the final pin modes and attach the interrupts.
void check_inputs() {
    const struct { int pin; const char *name; } lines[] = {
        {PIN_ENC_L, "left encoder (GPIO10)"}, {PIN_ENC_R, "right encoder (GPIO11)"},
        {PIN_IR_L, "IR receiver L (GPIO12)"}, {PIN_IR_C, "IR receiver C (GPIO13)"}, {PIN_IR_R, "IR receiver R (GPIO14)"},
    };
    if (!ENCODERS_FITTED) Serial.println("check: encoders not fitted (config.h), speed estimated from motor command");
    for (const auto &l : lines) {
        if (!ENCODERS_FITTED && (l.pin == PIN_ENC_L || l.pin == PIN_ENC_R)) continue;
        if (floating(l.pin)) problem(l.name);
        else Serial.printf("check: ok %s\n", l.name);
    }

    if (VBAT_FIXED_V > 0) {
        Serial.printf("check: VBAT FIXED at %.2f V in config.h, battery is not measured\n", VBAT_FIXED_V);
        missing++;
        return;
    }
    analogSetPinAttenuation(PIN_VBAT, ADC_11db);
    float lo = 1e9f, hi = 0, sum = 0;
    for (int i = 0; i < 16; i++) {
        float v = analogReadMilliVolts(PIN_VBAT) * VBAT_DIVIDER * VBAT_SCALE / 1000.0f;
        lo = fminf(lo, v), hi = fmaxf(hi, v), sum += v;
        delay(2);
    }
    float v = sum / 16;
    if (v < VBAT_PRESENT_MIN_V || hi - lo > 1.0f)
        Serial.printf("check: MISSING battery divider on GPIO1 (reads %.2f V, spread %.2f V); will not arm\n", v,
                      hi - lo), missing++;
    else if (v < BATT_WARN_V) Serial.printf("check: battery LOW %.2f V\n", v), missing++;
    else Serial.printf("check: ok battery %.2f V\n", v);
}

// After imu_begin failed: show what answers on the bus, so wiring and address problems can be told apart.
int scan_bus(int sda, int scl) {
    Wire.end();
    Wire.begin(sda, scl, 100000);
    int found = 0;
    for (uint8_t a = 1; a < 127; a++) {
        Wire.beginTransmission(a);
        if (Wire.endTransmission() == 0) Serial.printf("check: I2C device at 0x%02x (SDA %d, SCL %d)\n", a, sda, scl), found++;
    }
    return found;
}

void scan_i2c() {
    Wire.end();
    // GY-521 has 4.7k pull-ups: a powered module wired to these pins holds both lines high.
    bool sda_float = floating(PIN_SDA), scl_float = floating(PIN_SCL);
    Serial.printf("check: SDA (GPIO%d) %s, SCL (GPIO%d) %s\n", PIN_SDA, sda_float ? "FLOATING" : "pulled up", PIN_SCL,
                  scl_float ? "FLOATING" : "pulled up");
    if (sda_float && scl_float) Serial.println("check: no pull-ups seen: MPU6050 unpowered (VCC/GND) or not on these pins");
    if (scan_bus(PIN_SDA, PIN_SCL)) Serial.println("check: MPU6050 expected at 0x68 (AD0 low)");
    else if (scan_bus(PIN_SCL, PIN_SDA)) Serial.println("check: answers with SDA/SCL SWAPPED: swap the two wires");
    else Serial.println("check: no I2C device in either pin order");
    Wire.end();
    Wire.begin(PIN_SDA, PIN_SCL, 400000);
}
}  // namespace

void setup() {
    Serial.begin(115200);
    delay(200);
    Serial.println("robot: boot self-check");
    report_reset();
    read_crash();
    check_inputs();
    if (!drive_begin()) problem("motor PWM setup, motors stay off");   // motors off before anything slow
    Serial.println("check: motor driver has no feedback; verify with `bench`, `motor l 20 500`, `enc`");
    Serial.println("check: dock pad is open when idle, not testable at boot (see `pins`)");
    Serial.println("robot: motors off, IMU start (gyro calibrates ~5 s only if none saved)");
    if (!imu_begin()) problem("MPU6050 IMU, balancing will not arm"), scan_i2c();
    else Serial.println("check: ok IMU");
    if (!link_begin()) problem("radio (SoftAP/ESP-NOW): no glove, no telemetry");
    else Serial.println("check: ok radio");
    robot_begin();
    console_begin();
    if (missing) Serial.printf("robot: self-check found %d problem(s), see `check:` lines above\n", missing);
    else Serial.println("robot: self-check passed");
    Serial.println(BOOT_IN_BENCH ? "robot: ready, motors off (bench); `exit` or the site starts balance" : "robot: ready, hold upright to start balancing");
}

void loop() { vTaskDelete(nullptr); }   // all work is in the control and console tasks
