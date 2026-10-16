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

    SeqFilter s;
    assert(s.accept(5) && !s.accept(5) && !s.accept(5) && s.accept(6) && s.accept(5));

    assert(ir_steer(false, true, false) == Steer::Ahead);
    assert(ir_steer(true, true, true) == Steer::Ahead);
    assert(ir_steer(true, true, false) == Steer::Left);
    assert(ir_steer(false, false, true) == Steer::Right);
    assert(ir_steer(false, false, false) == Steer::None);
    assert(ir_steer(true, false, true) == Steer::None);

    assert(battery_pct(12.6f, 10.5f, 12.6f) == 100 && battery_pct(9, 10.5f, 12.6f) == 0);
    assert(battery_pct(11.55f, 10.5f, 12.6f) == 50);

    assert(motor_duty(0, 12, 7.5f, 0.06f) == 0);
    assert(near(motor_duty(1, 12.6f, 7.5f, 0.06f), 7.5f / 12.6f));    // full command never exceeds 7.5 V
    assert(motor_duty(-0.5f, 12, 7.5f, 0.06f) < 0);
    assert(near(motor_duty(0.01f, 15, 7.5f, 0.1f), (0.1f + 0.9f * 0.01f) * 0.5f));

    assert(near(wrap180(190), -170) && near(fabsf(wrap180(-540)), 180));   // ±180 are the same heading
    puts("logic: all checks passed");
}
