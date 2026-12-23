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
WiFiUDP udp, cmd_udp;
IPAddress client_ip;
uint16_t client_port = 0;
uint32_t client_seen_ms = 0;
SeqFilter seq_filter;
volatile uint32_t glove_seen_ms = 0;
volatile bool glove_seen = false;
volatile uint8_t glove_rx_cmd = CMD_STOP;   // last command received, applied or not (L2 glove_cmd)
const IPAddress BROADCAST(192, 168, 4, 255);

bool from_glove(const uint8_t *mac) {
    static const uint8_t any[6] = {0, 0, 0, 0, 0, 0};
    return memcmp(GLOVE_MAC, any, 6) == 0 || memcmp(mac, GLOVE_MAC, 6) == 0;
}

// Runs in the Wi-Fi task: validate, drop resends and heartbeats, hand the rest to the control task.
void on_recv(const uint8_t *mac, const uint8_t *data, int len) {
    if (len != 2 || !from_glove(mac)) return;
    uint32_t now = millis();
    glove_seen_ms = now;
    glove_seen = true;
    uint8_t seq = data[0], cmd = data[1];
    if (cmd == CMD_HEARTBEAT || cmd > CMD_RIGHT) return;
    glove_rx_cmd = cmd;
    if (!seq_filter.accept(seq, now, SEQ_FORGET_MS)) return;
    xQueueSend(glove_cmds, &cmd, 0);
}
}  // namespace

bool link_begin() {
    glove_cmds = xQueueCreate(8, sizeof(uint8_t));
    WiFi.mode(WIFI_AP);
    const IPAddress ap(192, 168, 4, 1), mask(255, 255, 255, 0);   // L2 broadcasts to 192.168.4.255
    if (!WiFi.softAPConfig(ap, ap, mask) || !WiFi.softAP(AP_SSID, AP_PASSWORD, WIFI_CHANNEL)) return false;
    esp_wifi_set_ps(WIFI_PS_NONE);
    WiFi.setTxPower(static_cast<wifi_power_t>(WIFI_TX_QDBM));   // smaller current spikes on the battery BEC; still covers a room
    udp.begin(TELEMETRY_PORT);
    cmd_udp.begin(CMD_PORT);   // before ESP-NOW: if that fails the dashboard must still reach the robot
    if (esp_now_init() != ESP_OK) return false;
    esp_now_register_recv_cb(on_recv);
    Serial.printf("link: SoftAP %s ch %u, AP MAC %s (put this in the glove)\n", AP_SSID, WIFI_CHANNEL,
                  WiFi.softAPmacAddress().c_str());
    return true;
}

void link_send(const Telemetry &t) {
    char buf[192];
    uint8_t glove = link_glove_age_ms() > GLOVE_LOST_MS ? CMD_HEARTBEAT : glove_rx_cmd;   // 255 = no glove
    int n = snprintf(buf, sizeof buf,
                     "{\"t_ms\":%lu,\"tilt_deg\":%.2f,\"charging\":%s,\"battery_pct\":%u,\"mode\":%u,\"last_cmd\":%u,"
                     "\"glove_cmd\":%u}",
                     (unsigned long)t.t_ms, t.tilt_deg, t.charging ? "true" : "false", t.battery_pct, t.mode,
                     t.last_cmd, glove);
    if (n <= 0 || n >= (int)sizeof buf) return;
    udp.beginPacket(BROADCAST, TELEMETRY_PORT);
    udp.write((const uint8_t *)buf, n);
    udp.endPacket();
}

uint32_t link_glove_age_ms() { return glove_seen ? millis() - glove_seen_ms : UINT32_MAX; }

size_t link_poll_cmd(char *buf, size_t n) {
    if (cmd_udp.parsePacket() <= 0) return 0;
    size_t len = cmd_udp.read((uint8_t *)buf, n - 1);
    while (cmd_udp.available()) cmd_udp.read();   // drop an oversized tail
    buf[len] = 0;
    client_ip = cmd_udp.remoteIP();
    client_port = cmd_udp.remotePort();
    client_seen_ms = millis();
    return len;
}

bool link_client_active() { return client_port && millis() - client_seen_ms < DASH_TIMEOUT_MS; }

void link_reply(const char *text, size_t len) {
    if (!link_client_active() || !len) return;
    cmd_udp.beginPacket(client_ip, client_port);
    cmd_udp.write((const uint8_t *)text, len);
    cmd_udp.endPacket();
}
