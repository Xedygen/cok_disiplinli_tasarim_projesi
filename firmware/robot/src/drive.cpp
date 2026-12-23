#include "drive.h"

#include <Arduino.h>

#include "config.h"
#include "logic.h"

namespace {
constexpr int CH_L = 0, CH_R = 1;
constexpr uint32_t PWM_MAX = (1u << PWM_BITS) - 1;

// Written only by the ISRs (ticks, edge times) or only by the control task (dir). 32-bit reads are atomic.
volatile int32_t ticks_l = 0, ticks_r = 0;
volatile uint32_t edge_us_l = 0, edge_us_r = 0;
volatile int8_t dir_l = 1, dir_r = 1;

void IRAM_ATTR on_enc_l() {
    uint32_t t = micros();
    if (t - edge_us_l < ENC_DEBOUNCE_US) return;   // LM393 chatter
    edge_us_l = t;
    ticks_l += dir_l;
}
void IRAM_ATTR on_enc_r() {
    uint32_t t = micros();
    if (t - edge_us_r < ENC_DEBOUNCE_US) return;
    edge_us_r = t;
    ticks_r += dir_r;
}

void set_one(int ch, int in1, int in2, float duty, bool reversed) {
    if (reversed) duty = -duty;
    digitalWrite(in1, duty > 0);
    digitalWrite(in2, duty < 0);
    ledcWrite(ch, (uint32_t)(fabsf(duty) * PWM_MAX));
}
float deadband = MOTOR_DEADBAND, v_max = MOTOR_V_MAX;
bool pwm_ok = false;   // PWM setup failed -> drive_set keeps the motors off
float cmd_avg = 0;     // last command actually applied, (left + right) / 2
}  // namespace

bool drive_begin() {
    for (int p : {PIN_AIN1, PIN_AIN2, PIN_BIN1, PIN_BIN2, PIN_STBY}) pinMode(p, OUTPUT);
    digitalWrite(PIN_STBY, LOW);
    bool ok = ledcSetup(CH_L, PWM_HZ, PWM_BITS) != 0 && ledcSetup(CH_R, PWM_HZ, PWM_BITS) != 0;
    ledcAttachPin(PIN_PWMA, CH_L);
    ledcAttachPin(PIN_PWMB, CH_R);
    if (ENCODERS_FITTED) {
        pinMode(PIN_ENC_L, INPUT_PULLUP);
        pinMode(PIN_ENC_R, INPUT_PULLUP);
        attachInterrupt(PIN_ENC_L, on_enc_l, CHANGE);
        attachInterrupt(PIN_ENC_R, on_enc_r, CHANGE);
    }
    pwm_ok = ok;
    drive_off();
    return ok;
}

void drive_set(float left, float right, float vbat) {
    if (!pwm_ok) return drive_off();
    dir_l = enc_dir(dir_l, left, ENC_DIR_MIN_CMD);
    dir_r = enc_dir(dir_r, right, ENC_DIR_MIN_CMD);
    float dl = motor_duty(left, vbat, v_max, deadband);
    float dr = motor_duty(right, vbat, v_max, deadband);
    digitalWrite(PIN_STBY, HIGH);
    set_one(CH_L, PIN_AIN1, PIN_AIN2, dl, MOTOR_L_REVERSED);
    set_one(CH_R, PIN_BIN1, PIN_BIN2, dr, MOTOR_R_REVERSED);
    cmd_avg = (left + right) / 2;
}

void drive_set_limits(float d, float v) { deadband = d, v_max = v; }

void drive_off() {
    cmd_avg = 0;
    ledcWrite(CH_L, 0);
    ledcWrite(CH_R, 0);
    for (int p : {PIN_AIN1, PIN_AIN2, PIN_BIN1, PIN_BIN2, PIN_STBY}) digitalWrite(p, LOW);
}

void drive_ticks(int32_t &left, int32_t &right) {
    left = ticks_l;
    right = ticks_r;
}
float drive_left_m() { return ticks_l * M_PER_TICK; }
float drive_right_m() { return ticks_r * M_PER_TICK; }
float drive_cmd() { return cmd_avg; }
