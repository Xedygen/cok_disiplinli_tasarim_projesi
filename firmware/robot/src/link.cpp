#include "link.h"

#include <Arduino.h>
#include <WiFi.h>
#include <WiFiUdp.h>
#include <esp_now.h>
#include <esp_wifi.h>

#include "config.h"
#include "logic.h"

#if __has_include("secrets.h")
#include "secrets.h"
#else
#error "Copy include/secrets.h.example to include/secrets.h and set the SoftAP password"
#endif

QueueHandle_t glove_cmds;

namespace {
WiFiUDP udp;
SeqFilter seq_filter;
const IPAddress BROADCAST(192, 168, 4, 255);

bool from_glove(const uint8_t *mac) {
    static const uint8_t any[6] = {0, 0, 0, 0, 0, 0};
    return memcmp(GLOVE_MAC, any, 6) == 0 || memcmp(mac, GLOVE_MAC, 6) == 0;
}

// Runs in the Wi-Fi task: validate, drop resends and heartbeats, hand the rest to the control task.
void on_recv(const uint8_t *mac, const uint8_t *data, int len) {
    if (len != 2 || !from_glove(mac)) return;
    uint8_t seq = data[0], cmd = data[1];
    if (cmd == CMD_HEARTBEAT || cmd > CMD_RIGHT || !seq_filter.accept(seq)) return;
    xQueueSend(glove_cmds, &cmd, 0);
}
}  // namespace

bool link_begin() {
    glove_cmds = xQueueCreate(8, sizeof(uint8_t));
    WiFi.mode(WIFI_AP);
    if (!WiFi.softAP(AP_SSID, AP_PASSWORD, WIFI_CHANNEL)) return false;
    esp_wifi_set_ps(WIFI_PS_NONE);
    if (esp_now_init() != ESP_OK) return false;
    esp_now_register_recv_cb(on_recv);
    udp.begin(TELEMETRY_PORT);
    Serial.printf("link: SoftAP %s ch %u, AP MAC %s (put this in the glove)\n", AP_SSID, WIFI_CHANNEL,
                  WiFi.softAPmacAddress().c_str());
    return true;
}

void link_send(const Telemetry &t) {
    char buf[160];
    int n = snprintf(buf, sizeof buf,
                     "{\"t_ms\":%lu,\"tilt_deg\":%.2f,\"charging\":%s,\"battery_pct\":%u,\"mode\":%u,\"last_cmd\":%u}",
                     (unsigned long)t.t_ms, t.tilt_deg, t.charging ? "true" : "false", t.battery_pct, t.mode,
                     t.last_cmd);
    if (n <= 0 || n >= (int)sizeof buf) return;
    udp.beginPacket(BROADCAST, TELEMETRY_PORT);
    udp.write((const uint8_t *)buf, n);
    udp.endPacket();
}
