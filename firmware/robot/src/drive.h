// TB6612FNG motors and the single-channel slot encoders.
#pragma once
#include <stdint.h>

bool drive_begin();                                    // false if the PWM timer could not be set up
void drive_set(float left, float right, float vbat);   // commands in [-1, 1]; control task only
void drive_set_limits(float deadband, float v_max);    // live tuning; control task only
void drive_off();                                      // STBY low, both motors coast

// Signed wheel ticks / metres since boot. The slot sensors cannot tell direction, so each tick takes the sign of the
// motor command (see enc_dir in logic.h). Safe to read from any core.
void drive_ticks(int32_t &left, int32_t &right);
float drive_left_m();
float drive_right_m();

// Mean of the last applied left/right command, 0 after drive_off. Control task only.
float drive_cmd();

// Back-EMF sense (EMF_FITTED): floats both motors for ~EMF_SETTLE_US + 12 ADC reads (~0.5 ms), then restores them.
// Signs follow the command: positive = the way a positive command turns the wheel. Control task only.
struct DriveEmf {
    float emf_l, emf_r;   // V
    float v_l, v_r;       // applied average motor voltage just before (duty * vbat), V
};
void drive_emf(DriveEmf &e, float diode_v);
