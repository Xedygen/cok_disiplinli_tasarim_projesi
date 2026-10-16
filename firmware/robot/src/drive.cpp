#include "drive.h"

#include <Arduino.h>

#include "config.h"
#include "logic.h"

namespace {
constexpr int CH_L = 0, CH_R = 1;
constexpr uint32_t PWM_MAX = (1u << PWM_BITS) - 1;

volatile int32_t ticks_l = 0, ticks_r = 0;
volatile int8_t dir_l = 1, dir_r = 1;

void IRAM_ATTR on_enc_l() { ticks_l += dir_l; }
void IRAM_ATTR on_enc_r() { ticks_r += dir_r; }

void set_one(int ch, int in1, int in2, float duty, bool reversed) {
    if (reversed) duty = -duty;
    digitalWrite(in1, duty > 0);
    digitalWrite(in2, duty < 0);
    ledcWrite(ch, (uint32_t)(fabsf(duty) * PWM_MAX));
}
}  // namespace

void drive_begin() {
    for (int p : {PIN_AIN1, PIN_AIN2, PIN_BIN1, PIN_BIN2, PIN_STBY}) pinMode(p, OUTPUT);
    ledcSetup(CH_L, PWM_HZ, PWM_BITS);
    ledcSetup(CH_R, PWM_HZ, PWM_BITS);
    ledcAttachPin(PIN_PWMA, CH_L);
    ledcAttachPin(PIN_PWMB, CH_R);
    pinMode(PIN_ENC_L, INPUT_PULLUP);
    pinMode(PIN_ENC_R, INPUT_PULLUP);
    attachInterrupt(PIN_ENC_L, on_enc_l, CHANGE);
    attachInterrupt(PIN_ENC_R, on_enc_r, CHANGE);
    drive_off();
}

void drive_set(float left, float right, float vbat) {
    float dl = motor_duty(left, vbat, MOTOR_V_MAX, MOTOR_DEADBAND);
    float dr = motor_duty(right, vbat, MOTOR_V_MAX, MOTOR_DEADBAND);
    if (dl != 0) dir_l = dl > 0 ? 1 : -1;
    if (dr != 0) dir_r = dr > 0 ? 1 : -1;
    digitalWrite(PIN_STBY, HIGH);
    set_one(CH_L, PIN_AIN1, PIN_AIN2, dl, MOTOR_L_REVERSED);
    set_one(CH_R, PIN_BIN1, PIN_BIN2, dr, MOTOR_R_REVERSED);
}

void drive_off() {
    ledcWrite(CH_L, 0);
    ledcWrite(CH_R, 0);
    digitalWrite(PIN_STBY, LOW);
}

float drive_left_m() { return ticks_l * M_PER_TICK; }
float drive_right_m() { return ticks_r * M_PER_TICK; }
