// Radio links: SoftAP for the phone, ESP-NOW from the glove (L1), UDP JSON telemetry broadcast (L2).
#pragma once
#include <stdint.h>

#include <freertos/FreeRTOS.h>
#include <freertos/queue.h>

enum Cmd : uint8_t { CMD_STOP = 0, CMD_FORWARD = 1, CMD_BACKWARD = 2, CMD_LEFT = 3, CMD_RIGHT = 4,
                     CMD_HEARTBEAT = 255 };

enum Mode : uint8_t { MODE_IDLE = 0, MODE_BALANCING = 1, MODE_MANUAL = 2, MODE_DOCKING = 3, MODE_DOCKED = 4,
                      MODE_FAULT = 5 };

struct Telemetry {
    uint32_t t_ms;
    float tilt_deg;
    bool charging;
    uint8_t battery_pct;
    uint8_t mode;
    uint8_t last_cmd;
};

// Deduplicated glove commands (heartbeats are filtered out). The control task polls it without blocking.
extern QueueHandle_t glove_cmds;

bool link_begin();
void link_send(const Telemetry &t);
uint32_t link_glove_age_ms();   // since the last glove packet (command or heartbeat); UINT32_MAX = never
