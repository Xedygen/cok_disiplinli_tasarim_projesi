// MPU6050 over I2C: pitch angle (complementary filter), pitch rate and yaw rate.
#pragma once

struct ImuSample {
    float pitch_deg;   // 0 = upright, positive = leaning forward
    float pitch_dps;
    float yaw_dps;     // positive = turning left (counter-clockwise seen from above)
    bool ok;
};

bool imu_begin();                 // wakes the chip and calibrates the gyro; keep the robot still
ImuSample imu_read(float dt);
