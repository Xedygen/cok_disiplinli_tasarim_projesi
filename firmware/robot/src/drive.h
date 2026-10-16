// TB6612FNG motors and the single-channel slot encoders.
#pragma once

void drive_begin();
void drive_set(float left, float right, float vbat);   // commands in [-1, 1]
void drive_off();                                      // STBY low, both motors coast

// Signed wheel travel in metres since boot. The slot sensors cannot tell direction, so each tick takes the sign of
// the motor command at that moment.
float drive_left_m();
float drive_right_m();
