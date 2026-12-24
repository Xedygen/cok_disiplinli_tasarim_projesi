#include <Preferences.h>
#include "imu.h"

#include <Arduino.h>
#include <Wire.h>

#include "config.h"
#include "logic.h"

namespace {
constexpr uint8_t ADDR = 0x68;
constexpr uint8_t REG_PWR_MGMT_1 = 0x6B, REG_CONFIG = 0x1A, REG_GYRO_CONFIG = 0x1B, REG_ACCEL_CONFIG = 0x1C;
constexpr uint8_t REG_ACCEL_XOUT_H = 0x3B, REG_WHO_AM_I = 0x75;
constexpr float GYRO_LSB_PER_DPS = 65.5f;   // +-500 dps
constexpr int CAL_SAMPLES = 2000, CAL_TRIES = 3;    // ~5 s per try at ~2.5 ms a sample

ComplementaryFilter filter(FILTER_ALPHA);
float gyro_bias[3] = {0, 0, 0};
bool ready = false;

bool write_reg(uint8_t reg, uint8_t val) {
    Wire.beginTransmission(ADDR);
    Wire.write(reg);
    Wire.write(val);
    return Wire.endTransmission() == 0;
}

// accel[3] in raw counts, gyro[3] in dps (bias not removed)
bool read_raw(int16_t accel[3], float gyro[3]) {
    Wire.beginTransmission(ADDR);
    Wire.write(REG_ACCEL_XOUT_H);
    if (Wire.endTransmission(false) != 0 || Wire.requestFrom(ADDR, (uint8_t)14) != 14) return false;
    int16_t v[7];
    for (auto &x : v) {   // two statements: operand order of `a | b` is unspecified in C++
        int hi = Wire.read();
        x = (int16_t)((hi << 8) | Wire.read());
    }
    for (int i = 0; i < 3; i++) {
        accel[i] = v[i];
        gyro[i] = v[4 + i] / GYRO_LSB_PER_DPS;   // v[3] is temperature
    }
    return true;
}

// Average the gyro while still. Returns false on I2C error; `spread` = worst max-min over the three axes.
bool calibrate(float &spread) {
    int16_t a[3];
    float g[3], sum[3] = {0, 0, 0}, lo[3] = {1e9f, 1e9f, 1e9f}, hi[3] = {-1e9f, -1e9f, -1e9f};
    for (int n = 0; n < CAL_SAMPLES; n++) {
        if (!read_raw(a, g)) return false;
        for (int i = 0; i < 3; i++) {
            sum[i] += g[i];
            lo[i] = fminf(lo[i], g[i]);
            hi[i] = fmaxf(hi[i], g[i]);
        }
        delay(2);
    }
    spread = 0;
    for (int i = 0; i < 3; i++) {
        gyro_bias[i] = sum[i] / CAL_SAMPLES;
        spread = fmaxf(spread, hi[i] - lo[i]);
    }
    return true;
}
}  // namespace

bool imu_begin() {
    Wire.begin(PIN_SDA, PIN_SCL, 400000);
    Wire.setTimeOut(3);   // ms; the 50 ms default would stall the 200 Hz loop if the IMU drops out
    Wire.beginTransmission(ADDR);
    Wire.write(REG_WHO_AM_I);
    if (Wire.endTransmission(false) != 0 || Wire.requestFrom(ADDR, (uint8_t)1) != 1) return false;
    Serial.printf("imu: WHO_AM_I 0x%02x (MPU6050 0x68, clones 0x70/0x72)\n", Wire.read());
    if (!(write_reg(REG_PWR_MGMT_1, 0x01) &&      // wake, PLL on gyro X
          write_reg(REG_CONFIG, 0x03) &&           // DLPF ~44 Hz
          write_reg(REG_GYRO_CONFIG, 0x08) &&      // +-500 dps
          write_reg(REG_ACCEL_CONFIG, 0x08)))      // +-4 g
        return false;
    delay(100);
    // The bias saved by the last good calibration is reused, so boot needs no 5 s still period. Clone bias drifts
    // ~1 dps with temperature, which the complementary filter turns into ~0.25 deg of tilt; auto-trim absorbs that.
    // Re-measure with `bench` then `cal`, robot still. ponytail: no drift check at boot; add one if tilt walks.
    Preferences p;
    p.begin("imu", true);
    bool saved = p.getBytes("gyro_bias", gyro_bias, sizeof gyro_bias) == sizeof gyro_bias;
    p.end();
    if (saved) Serial.printf("imu: saved gyro bias %.2f %.2f %.2f dps (recalibrate: bench, cal)\n", gyro_bias[0],
                             gyro_bias[1], gyro_bias[2]);
    else if (!imu_calibrate()) return false;
    ready = true;
    return true;
}

bool imu_calibrate() {
    float spread = 0;
    for (int t = 1; t <= CAL_TRIES; t++) {
        if (!calibrate(spread)) return false;
        if (spread <= IMU_CAL_MAX_SPREAD_DPS) break;
        Serial.printf("imu: moved during gyro calibration (spread %.1f dps), try %d/%d\n", spread, t, CAL_TRIES);
    }
    if (spread > IMU_CAL_MAX_SPREAD_DPS) {
        Serial.println("imu: WARNING gyro bias taken while moving, not saved; run `cal` again still");
    } else {
        Preferences p;
        p.begin("imu", false);
        p.putBytes("gyro_bias", gyro_bias, sizeof gyro_bias);
        p.end();
    }
    Serial.printf("imu: gyro bias %.2f %.2f %.2f dps\n", gyro_bias[0], gyro_bias[1], gyro_bias[2]);
    return true;
}

void imu_set_alpha(float a) { filter.alpha = a; }

ImuSample imu_read(float dt) {
    ImuSample s = {};
    if (!ready || !read_raw(s.accel_raw, s.gyro_dps)) return s;   // ok = false
    for (int i = 0; i < 3; i++) s.gyro_dps[i] -= gyro_bias[i];
    // Leaning forward tips the front axis down, so it reads -g*sin(pitch): hence the minus.
    float fwd = IMU_FWD_SIGN * s.accel_raw[IMU_FWD_AXIS], up = IMU_UP_SIGN * s.accel_raw[IMU_UP_AXIS];
    s.accel_pitch = atan2f(-fwd, up) * 180.0f / PI;
    s.pitch_dps = IMU_PITCH_GYRO_SIGN * s.gyro_dps[IMU_AXLE_AXIS];
    s.pitch_deg = filter.update(s.accel_pitch, s.pitch_dps, dt);
    s.yaw_dps = IMU_YAW_GYRO_SIGN * s.gyro_dps[IMU_UP_AXIS];
    s.ok = true;
    return s;
}
