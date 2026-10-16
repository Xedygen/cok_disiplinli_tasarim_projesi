// Hardware-free control pieces, unit-tested on the host (test/test_logic.cpp).
#pragma once
#include <math.h>
#include <stdint.h>

inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

struct Pid {
    float kp, ki, kd, i_limit;
    float integral = 0;

    Pid(float p, float i, float d, float lim) : kp(p), ki(i), kd(d), i_limit(lim) {}

    // `rate` is the measured derivative of the error source (e.g. gyro), which avoids derivative kick.
    float update(float error, float rate, float dt) {
        integral = clampf(integral + error * dt, -i_limit, i_limit);
        return kp * error + ki * integral + kd * rate;
    }
    void reset() { integral = 0; }
};

// Gyro-integrated angle pulled slowly toward the accelerometer angle.
struct ComplementaryFilter {
    float alpha, angle = 0;
    bool primed = false;

    explicit ComplementaryFilter(float a) : alpha(a) {}

    float update(float accel_angle, float gyro_rate, float dt) {
        if (!primed) {
            angle = accel_angle;
            primed = true;
        } else {
            angle = alpha * (angle + gyro_rate * dt) + (1 - alpha) * accel_angle;
        }
        return angle;
    }
};

// L1: drop resends of the same seq (glove repeats each command up to 3 times).
struct SeqFilter {
    int last = -1;
    bool accept(uint8_t seq) {
        if (seq == last) return false;
        last = seq;
        return true;
    }
};

enum class Steer { None, Left, Ahead, Right };

// Pick a steering action from which IR receivers see the station beacon.
inline Steer ir_steer(bool left, bool centre, bool right) {
    if (centre && left == right) return Steer::Ahead;
    if (left && !right) return Steer::Left;
    if (right && !left) return Steer::Right;
    return Steer::None;
}

inline uint8_t battery_pct(float volts, float empty, float full) {
    return (uint8_t)lroundf(clampf((volts - empty) / (full - empty), 0, 1) * 100);
}

// Motor duty with the deadband jumped and the battery-voltage cap applied. cmd in [-1, 1].
inline float motor_duty(float cmd, float vbat, float v_max, float deadband) {
    if (fabsf(cmd) < 1e-3f) return 0;
    float cap = vbat > 1 ? clampf(v_max / vbat, 0, 1) : 0.5f;
    float mag = deadband + (1 - deadband) * clampf(fabsf(cmd), 0, 1);
    return copysignf(mag * cap, cmd);
}

inline float wrap180(float deg) {
    while (deg > 180) deg -= 360;
    while (deg < -180) deg += 360;
    return deg;
}
