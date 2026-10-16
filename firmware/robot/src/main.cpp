// ÇDTP balancing robot. Control runs on core 1 (robot.cpp); this loop only sends telemetry from core 0.
#include <Arduino.h>

#include "config.h"
#include "drive.h"
#include "imu.h"
#include "link.h"
#include "robot.h"

void setup() {
    Serial.begin(115200);
    drive_begin();                                   // motors off first, whatever happens next
    Serial.println("robot: keep still, calibrating gyro");
    if (!imu_begin()) {
        Serial.println("robot: MPU6050 not found, motors stay off");
        for (;;) delay(1000);
    }
    if (!link_begin()) Serial.println("robot: radio failed, balancing without glove/telemetry");
    robot_begin();
    Serial.println("robot: ready, hold upright to start balancing");
}

void loop() {
    static uint32_t last = 0;
    if (millis() - last >= TELEMETRY_MS) {
        last = millis();
        link_send(robot_telemetry());
    }
    delay(5);
}
