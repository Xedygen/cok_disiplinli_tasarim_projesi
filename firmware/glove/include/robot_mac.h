#pragma once
#include <stdint.h>

// Robot SoftAP MAC, printed at robot boot ("link: ... AP MAC ..."). L1 sends here on channel 1.
static const uint8_t ROBOT_MAC[6] = {0x5A, 0xE6, 0xC5, 0x45, 0x87, 0x18};
static const uint8_t WIFI_CHANNEL = 1;
