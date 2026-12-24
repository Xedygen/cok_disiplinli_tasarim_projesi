// Host test for src/logic.h:  g++ -std=c++17 -Isrc test/test_logic.cpp -o /tmp/t && /tmp/t
#include <assert.h>
#include <stdio.h>
#include "logic.h"

static bool near(float a, float b, float eps = 1e-3f) { return fabsf(a - b) < eps; }

int main() {
    Pid pid(2, 1, 0.5f, 3);
    assert(near(pid.update(1, 0.2f, 0.5f), 2 * 1 + 1 * 0.5f + 0.5f * 0.2f));
    for (int i = 0; i < 100; i++) pid.update(10, 0, 1);
    assert(near(pid.integral, 3));                        // integral clamps

    ComplementaryFilter f(0.98f);
    assert(near(f.update(10, 0, 0.005f), 10));            // primes from the accelerometer
    for (int i = 0; i < 2000; i++) f.update(0, 0, 0.005f);
    assert(fabsf(f.angle) < 0.01f);                       // converges to the accelerometer angle
    float before = f.angle;
    f.update(before, 100, 0.01f);
    assert(f.angle > before + 0.9f);                      // follows the gyro short-term

    assert(near(motor_emf(0.1f, 0, 0.4f), 0.2f));          // slow: +-emf/2, low side reads 0
    assert(near(motor_emf(5, 0, 0.4f), 5.4f));             // fast: low side held at -vd
    assert(near(motor_emf(0, 3, 0.4f), -3.4f));            // reverse
    assert(near(motor_emf(0.4f, 0, 0.4f), 0.8f));          // continuous at the knee

    SeqFilter s;
    assert(s.accept(5, 0, 1000) && !s.accept(5, 3, 1000) && !s.accept(5, 6, 1000));   // resends dropped
    assert(s.accept(6, 10, 1000) && s.accept(5, 20, 1000));
    assert(!s.accept(5, 900, 1000) && s.accept(5, 1100, 1000));                    // same seq much later = new

    // Steering: all six cases, including L+R without C (beacon straight ahead, centre shadowed).
    assert(ir_steer(false, true, false) == Steer::Ahead);
    assert(ir_steer(true, true, true) == Steer::Ahead);
    assert(ir_steer(true, false, true) == Steer::Ahead);
    assert(ir_steer(true, true, false) == Steer::BearLeft);
    assert(ir_steer(false, true, true) == Steer::BearRight);
    assert(ir_steer(true, false, false) == Steer::Left);
    assert(ir_steer(false, false, true) == Steer::Right);
    assert(ir_steer(false, false, false) == Steer::None);
    assert(steer_side(Steer::BearRight, 1) == -1 && steer_side(Steer::Left, -1) == 1);
    assert(steer_side(Steer::None, -1) == -1 && steer_side(Steer::Ahead, 1) == 1);   // keeps last side

    DriveSp d = dock_drive(Steer::Ahead, 1, false, 0.08f, 30, 25);
    assert(near(d.v, 0.08f) && near(d.yaw, 0));
    d = dock_drive(Steer::BearLeft, 1, false, 0.08f, 30, 25);
    assert(near(d.v, 0.04f) && near(d.yaw, 15));                    // positive yaw = left
    d = dock_drive(Steer::Right, 1, false, 0.08f, 30, 25);
    assert(near(d.v, 0) && near(d.yaw, -30));
    d = dock_drive(Steer::None, -1, false, 0.08f, 30, 25);
    assert(near(d.v, 0) && near(d.yaw, 0));                         // brief dropout: hold still
    d = dock_drive(Steer::None, -1, true, 0.08f, 30, 25);
    assert(near(d.v, 0) && near(d.yaw, -25));                       // searching: spin toward last side

    // Arming: upright, IMU ok, off the dock, battery high enough.
    assert(arm_ready(true, 1, 3, false, 11.5f, 10.5f));
    assert(!arm_ready(false, 1, 3, false, 11.5f, 10.5f));
    assert(!arm_ready(true, 4, 3, false, 11.5f, 10.5f));
    assert(!arm_ready(true, 1, 3, true, 11.5f, 10.5f));
    assert(!arm_ready(true, 1, 3, false, 10.2f, 10.5f));

    // Chained steps: FORWARD while FORWARD is still running adds 0.5 m to the target (C1: 2 x FORWARD = 1 m).
    float tx = chain_target(false, 0, 0.2f, 0.5f);
    assert(near(tx, 0.7f) && near(chain_target(true, tx, 0.4f, 0.5f), 1.2f));

    // Debounce: needs 3 identical samples to change.
    Debounce db(3);
    assert(!db.update(true) && !db.update(true) && db.update(true));
    assert(db.update(false) && db.update(true) && db.update(false) && db.update(false) && !db.update(false));

    // Encoder direction follows commands above the threshold, keeps the last one below it.
    assert(enc_dir(1, -0.5f, 0.05f) == -1 && enc_dir(-1, 0.02f, 0.05f) == -1 && enc_dir(-1, 0.3f, 0.05f) == 1);

    // Sliding speed: 1 m/s ramp sampled at 200 Hz, also with jittery dt.
    SlidingRate<20> sr;
    float x = 0, v = 0;
    for (int i = 0; i < 100; i++) {
        float dt = (i % 2) ? 0.004f : 0.006f;
        x += 1.0f * dt;
        v = sr.update(x, dt);
    }
    assert(near(v, 1.0f, 1e-3f));

    // Low-pass: settles to the input, tau sets the speed.
    float y = 0;
    for (int i = 0; i < 100; i++) y = lowpass(y, 12, 0.05f, 5.0f);   // 5 s at tau 5 s -> ~63 %
    assert(y > 7.0f && y < 8.2f);

    assert(battery_pct(12.6f, 10.5f, 12.6f) == 100 && battery_pct(9, 10.5f, 12.6f) == 0);
    assert(battery_pct(11.55f, 10.5f, 12.6f) == 50);

    assert(motor_duty(0, 12, 7.5f, 0.06f) == 0);
    assert(near(motor_duty(1, 12.6f, 6.0f, 0.06f), 6.0f / 12.6f));    // full command never exceeds 6 V
    assert(motor_duty(-0.5f, 12, 7.5f, 0.06f) < 0);
    assert(near(motor_duty(0.05f, 15, 7.5f, 0.1f), (0.1f + 0.9f * 0.05f) * 0.5f));   // past the ramp: full offset
    assert(near(motor_duty(0.015f, 12, 12, 0.08f), 0.5f * (0.08f + 0.92f * 0.015f)));  // half way up the ramp
    assert(fabsf(motor_duty(0.002f, 12, 12, 0.08f)) < 0.01f);                         // no jump at zero

    assert(near(wrap180(190), -170) && near(fabsf(wrap180(-540)), 180));   // ±180 are the same heading
    // auto-trim: learns while standing, frozen while lifted (replay of the 2026-12-24 lift: u_avg -> -0.65 for 4 s)
    float tr = 0;
    for (int i = 0; i < 1000; i++) tr = auto_trim_step(tr, 1, 0.1f, 0.3f, 4, 0.005f);
    assert(near(tr, 0.5f));                                       // 5 s at mean 0.1 -> +0.5 deg
    float held = tr;
    for (int i = 0; i < 800; i++) tr = auto_trim_step(tr, 1, -0.65f, 0.3f, 4, 0.005f);
    assert(near(tr, held));                                       // lifted: no wind-up
    for (int i = 0; i < 10000; i++) tr = auto_trim_step(tr, 1, 0.29f, 0.3f, 4, 0.005f);
    assert(near(tr, 4));                                          // still clamped

    SatGuard g;
    bool trip = false;
    for (int i = 0; i < 300; i++) trip |= g.update(i % 2 ? 1 : -1, 0.95f, 2, 0.005f);
    assert(!trip);                                                // 1.5 s of bang-bang recovery: no trip
    g.update(0.5f, 0.95f, 2, 0.005f);
    assert(g.t == 0);                                             // any unsaturated loop resets
    for (int i = 0; i < 390; i++) assert(!g.update(-1, 0.95f, 2, 0.005f));
    for (int i = 0; i < 20; i++) trip |= g.update(-1, 0.95f, 2, 0.005f);
    assert(trip);                                                 // ~2 s pinned: lifted
    puts("logic: all checks passed");
}
