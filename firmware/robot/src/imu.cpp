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
constexpr int CAL_SAMPLES = 500;

ComplementaryFilter filter(FILTER_ALPHA);
float gyro_bias[3] = {0, 0, 0};

bool write_reg(uint8_t reg, uint8_t val) {
    Wire.beginTransmission(ADDR);
    Wire.write(reg);
    Wire.write(val);
    return Wire.endTransmission() == 0;
}

// accel[3] in raw counts, gyro[3] in dps (bias not removed)
bool read_raw(float accel[3], float gyro[3]) {
    Wire.beginTransmission(ADDR);
    Wire.write(REG_ACCEL_XOUT_H);
    if (Wire.endTransmission(false) != 0 || Wire.requestFrom(ADDR, (uint8_t)14) != 14) return false;
    int16_t v[7];
    for (auto &x : v) x = (int16_t)((Wire.read() << 8) | Wire.read());
    for (int i = 0; i < 3; i++) {
        accel[i] = v[i];
        gyro[i] = v[4 + i] / GYRO_LSB_PER_DPS;   // v[3] is temperature
    }
    return true;
}
}  // namespace

bool imu_begin() {
    Wire.begin(PIN_SDA, PIN_SCL, 400000);
    Wire.beginTransmission(ADDR);
    Wire.write(REG_WHO_AM_I);
    if (Wire.endTransmission(false) != 0 || Wire.requestFrom(ADDR, (uint8_t)1) != 1) return false;
    Wire.read();
    if (!(write_reg(REG_PWR_MGMT_1, 0x01) &&      // wake, PLL on gyro X
          write_reg(REG_CONFIG, 0x03) &&           // DLPF ~44 Hz
          write_reg(REG_GYRO_CONFIG, 0x08) &&      // +-500 dps
          write_reg(REG_ACCEL_CONFIG, 0x08)))      // +-4 g
        return false;
    delay(100);
    float a[3], g[3], sum[3] = {0, 0, 0};
    for (int n = 0; n < CAL_SAMPLES; n++) {
        if (!read_raw(a, g)) return false;
        for (int i = 0; i < 3; i++) sum[i] += g[i];
        delay(2);
    }
    for (int i = 0; i < 3; i++) gyro_bias[i] = sum[i] / CAL_SAMPLES;
    return true;
}

ImuSample imu_read(float dt) {
    float a[3], g[3];
    if (!read_raw(a, g)) return {filter.angle, 0, 0, false};
    for (int i = 0; i < 3; i++) g[i] -= gyro_bias[i];
    float fwd = IMU_FWD_SIGN * a[IMU_FWD_AXIS], up = IMU_UP_SIGN * a[IMU_UP_AXIS];
    float accel_pitch = atan2f(fwd, up) * 180.0f / PI;
    float pitch_rate = IMU_PITCH_GYRO_SIGN * g[IMU_AXLE_AXIS];
    float pitch = filter.update(accel_pitch, pitch_rate, dt);
    return {pitch, pitch_rate, IMU_YAW_GYRO_SIGN * g[IMU_UP_AXIS], true};
}
