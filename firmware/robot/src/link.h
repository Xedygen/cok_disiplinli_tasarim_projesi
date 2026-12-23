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
uint32_t link_glove_age_ms();

// Dashboard (tools/imu-dashboard): text commands arrive on CMD_PORT; replies and the fast stream go back to the
// last sender only, so the phone's 5 Hz broadcast is unchanged. Console task only.
size_t link_poll_cmd(char *buf, size_t n);          // one datagram as a C string, 0 = none
bool link_client_active();                          // a dashboard sent something within DASH_TIMEOUT_MS
void link_reply(const char *text, size_t len);      // to the dashboard, if active   // since the last glove packet (command or heartbeat); UINT32_MAX = never
