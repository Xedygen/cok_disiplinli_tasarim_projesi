// MPU6050 over I2C: pitch angle (complementary filter), pitch rate and yaw rate.
#pragma once
#include <stdint.h>

struct ImuSample {
    float pitch_deg;     // 0 = upright, positive = leaning forward
    float pitch_dps;
    float yaw_dps;       // positive = turning left (counter-clockwise seen from above)
    float accel_pitch;   // accelerometer-only pitch, for the bench check
    int16_t accel_raw[3];
    float gyro_dps[3];   // bias removed, chip axes
    bool ok;             // false = this read failed (the other fields are not updated)
};

bool imu_begin();                 // wakes the chip and calibrates the gyro; keep the robot still
ImuSample imu_read(float dt);     // control task only (one I2C user)
bool imu_calibrate();             // ~5 s gyro bias average, control task only, motors must be off
void imu_set_alpha(float a);      // complementary filter gyro weight, control task only
