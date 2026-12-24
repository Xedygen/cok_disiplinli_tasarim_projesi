// Hardware-free control pieces, unit-tested on the host (test/test_logic.cpp).
#pragma once
#include <math.h>
#include <stdint.h>

inline float clampf(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

// First-order low-pass with time constant tau.
inline float lowpass(float y, float x, float dt, float tau) { return y + (x - y) * (dt / (tau + dt)); }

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

// Rate of change of x over the last N samples (sliding window, updated every sample).
template <int N>
struct SlidingRate {
    float xs[N] = {}, dts[N] = {};
    int head = 0, count = 0;

    float update(float x, float dt) {
        float r = 0;
        if (count > 0) {
            int oldest = count < N ? 0 : head;
            float span = dt;                              // time from the oldest sample to now
            for (int i = 0; i < count; i++)
                if (i != oldest) span += dts[i];
            r = (x - xs[oldest]) / span;
        }
        xs[head] = x;
        dts[head] = dt;
        head = (head + 1) % N;
        if (count < N) count++;
        return r;
    }
};

// A boolean input that only changes after n identical samples in a row.
struct Debounce {
    int n, run = 0;
    bool state = false;
    explicit Debounce(int samples) : n(samples) {}
    bool update(bool raw) {
        if (raw == state) run = 0;
        else if (++run >= n) state = raw, run = 0;
        return state;
    }
};

// Single-channel encoder: each tick takes the sign of the motor command. Near zero the wheel is still turning the old
// way (inertia, backlash), so small commands keep the previous direction.
inline int8_t enc_dir(int8_t prev, float cmd, float min_cmd) {
    return fabsf(cmd) < min_cmd ? prev : (cmd > 0 ? 1 : -1);
}

// L1: drop resends of the same seq (glove repeats each command up to 3 times within a few ms). The same seq after
// forget_ms is a new command (glove rebooted, or 256 commands later).
struct SeqFilter {
    int last = -1;
    uint32_t last_ms = 0;
    bool accept(uint8_t seq, uint32_t now_ms, uint32_t forget_ms) {
        if (seq == last && now_ms - last_ms < forget_ms) return false;
        last = seq;
        last_ms = now_ms;
        return true;
    }
};

// Repeating the motion still in progress adds to its target (2 x FORWARD = 1 m for C1); otherwise start from here.
inline float chain_target(bool continuing, float target, float now, float step) {
    return (continuing ? target : now) + step;
}

enum class Steer { None, Left, BearLeft, Ahead, BearRight, Right };

// Pick a steering action from which IR receivers see the station beacon.
inline Steer ir_steer(bool left, bool centre, bool right) {
    if (left == right) return (centre || left) ? Steer::Ahead : Steer::None;   // L+R (with or without C) = ahead
    if (centre) return left ? Steer::BearLeft : Steer::BearRight;
    return left ? Steer::Left : Steer::Right;
}

// +1 = beacon last seen on the left, -1 = right. Search spins toward it.
inline int steer_side(Steer st, int prev) {
    if (st == Steer::Left || st == Steer::BearLeft) return 1;
    if (st == Steer::Right || st == Steer::BearRight) return -1;
    return prev;
}

struct DriveSp {
    float v, yaw;   // m/s forward, deg/s left
};

// Docking setpoints for a steering action. `searching` = beacon lost long enough to start spinning.
inline DriveSp dock_drive(Steer st, int side, bool searching, float speed, float turn, float search) {
    switch (st) {
        case Steer::Ahead: return {speed, 0};
        case Steer::BearLeft: return {speed / 2, turn / 2};
        case Steer::BearRight: return {speed / 2, -turn / 2};
        case Steer::Left: return {0, turn};
        case Steer::Right: return {0, -turn};
        default: return {0, searching ? side * search : 0};
    }
}

// IDLE/FAULT -> BALANCING: held upright, IMU working, not on the dock, battery above the alarm level.
inline bool arm_ready(bool imu_ok, float tilt, float arm_tilt, bool contact, float vbat, float min_v) {
    return imu_ok && fabsf(tilt) < arm_tilt && !contact && vbat >= min_v;
}

// Auto-trim learns the balance point only while really standing: mean command small. A big mean command means the
// robot is pushed, falling or held in the air (wheels free, the command no longer moves the body) and must not walk
// the trim: on 2026-12-24 a hand lift wound it to the -4 deg limit and the robot lunged over when set down.
inline float auto_trim_step(float trim, float rate, float u_avg, float u_max, float trim_max, float dt) {
    if (fabsf(u_avg) > u_max) return trim;
    return clampf(trim + rate * u_avg * dt, -trim_max, trim_max);
}

// Motor command pinned at full for this long while balancing = the wheels have no grip (picked up): cut the motors.
// Real recoveries saturate for at most ~1.6 s (log 2026-12-24); a hand lift held it for 4.3 s at full power.
struct SatGuard {
    float t = 0;
    bool update(float u, float u_sat, float limit_s, float dt) {
        t = fabsf(u) >= u_sat ? t + dt : 0;
        return t >= limit_s;
    }
};

inline uint8_t battery_pct(float volts, float empty, float full) {
    return (uint8_t)lroundf(clampf((volts - empty) / (full - empty), 0, 1) * 100);
}

// Motor duty with the deadband jumped and the battery-voltage cap applied. cmd in [-1, 1].
constexpr float DEADBAND_RAMP = 0.03f;   // |cmd| over which the deadband offset fades in
inline float motor_duty(float cmd, float vbat, float v_max, float deadband) {
    if (fabsf(cmd) < 1e-3f) return 0;
    float cap = vbat > 1 ? clampf(v_max / vbat, 0, 1) : 0.5f;
    float c = clampf(fabsf(cmd), 0, 1);
    float mag = deadband + (1 - deadband) * c;
    // Ramp the deadband jump in over tiny commands: a step at 0 turns gyro noise near upright into chatter.
    if (c < DEADBAND_RAMP) mag *= c / DEADBAND_RAMP;
    return copysignf(mag * cap, cmd);
}

// Back-EMF across a floating motor from its two terminal voltages, each divided to GND (the ADC reads a negative
// terminal as 0). Slow: they sit at +-emf/2. Faster: the low one is held at -vd by the driver's body diode.
// Sign: positive when terminal a is the higher one.
inline float motor_emf(float a, float b, float vd) {
    float pos = a > b ? a : b;
    float mag = pos + (pos < vd ? pos : vd);
    return a >= b ? mag : -mag;
}

inline float wrap180(float deg) {
    while (deg > 180) deg -= 360;
    while (deg < -180) deg += 360;
    return deg;
}
