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
