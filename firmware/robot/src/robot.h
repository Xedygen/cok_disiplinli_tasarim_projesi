// Control task (core 1, LOOP_HZ): balance, glove motion commands, docking, faults.
#pragma once
#include "link.h"

void robot_begin();              // starts the control task; call after imu_begin, drive_begin, link_begin
Telemetry robot_telemetry();     // thread-safe snapshot for the telemetry sender
