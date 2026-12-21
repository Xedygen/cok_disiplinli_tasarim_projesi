// Glove: MPU6050 tilt -> five commands -> ESP-NOW L1 {seq, cmd} to the robot (docs/interfaces.md).
#include <Adafruit_MPU6050.h>
#include <Preferences.h>
#include <Adafruit_Sensor.h>
#include <WiFi.h>
#include <Wire.h>
#include <esp_now.h>
#include <esp_wifi.h>
#include <math.h>

#include "robot_mac.h"

#if __has_include("secrets.h")
#include "secrets.h"
#else
#error "Copy include/secrets.h.example to include/secrets.h (robot SoftAP name and password)"
#endif

enum : uint8_t { CMD_STOP = 0, CMD_FORWARD = 1, CMD_BACKWARD = 2, CMD_LEFT = 3, CMD_RIGHT = 4, CMD_HEARTBEAT = 255 };
static const char *const CMD_NAME[] = {"DUR", "ILERI GIT", "GERI GIT", "SOLA GIT", "SAGA GIT"};

static const float THRESH_DEG = 35;          // first-test starting value
static const uint32_t LOOP_MS = 50;
static const uint32_t HEARTBEAT_MS = 500;
static const int RESENDS = 3;                // L1: same seq up to 3 times
static const uint32_t PRINT_MS = 200;
static const int8_t WIFI_TX_QDBM = 34;     // 8.5 dBm (0.25 dBm units): robot is close, smaller spikes on the battery

Adafruit_MPU6050 mpu;
float baseRoll = 0, basePitch = 0;
uint8_t seq = 0, cmd = CMD_STOP;
int resends_left = 0;
uint32_t last_tx = 0, last_print = 0;
volatile uint32_t tx_ok = 0, tx_fail = 0;

void on_sent(const uint8_t *, esp_now_send_status_t st) { st == ESP_NOW_SEND_SUCCESS ? tx_ok++ : tx_fail++; }

void read_angles(float &roll, float &pitch) {
    sensors_event_t a, g, t;
    mpu.getEvent(&a, &g, &t);
    float x = a.acceleration.x, y = a.acceleration.y, z = a.acceleration.z;
    roll = atan2(y, z) * 180.0 / PI;
    pitch = atan2(-x, sqrt(y * y + z * z)) * 180.0 / PI;
}

uint8_t classify(float dRoll, float dPitch) {
    if (dPitch > THRESH_DEG) return CMD_RIGHT;
    if (dPitch < -THRESH_DEG) return CMD_LEFT;
    if (dRoll > THRESH_DEG) return CMD_FORWARD;
    if (dRoll < -THRESH_DEG) return CMD_BACKWARD;
    return CMD_STOP;
}

void send(uint8_t s, uint8_t c) {
    const uint8_t pkt[2] = {s, c};
    esp_now_send(ROBOT_MAC, pkt, sizeof pkt);
    last_tx = millis();
}

// Brownout resets are counted in flash, so a reset loop on battery shows up at the next USB boot.
void report_reset() {
    esp_reset_reason_t r = esp_reset_reason();
    Preferences p;
    p.begin("boot", false);
    uint32_t brownouts = p.getUInt("brownout", 0) + (r == ESP_RST_BROWNOUT);
    if (r == ESP_RST_BROWNOUT) p.putUInt("brownout", brownouts);
    p.end();
    Serial.printf("glove: reset reason %d%s, brownout resets so far %lu\n", (int)r,
                  r == ESP_RST_BROWNOUT ? " (BROWNOUT: supply sagged)" : "", (unsigned long)brownouts);
}

bool radio_begin() {
    WiFi.mode(WIFI_STA);
    WiFi.setAutoReconnect(true);
    WiFi.begin(AP_SSID, AP_PASSWORD, WIFI_CHANNEL);   // join the robot SoftAP; keeps us on its channel
    esp_wifi_set_ps(WIFI_PS_NONE);
    WiFi.setTxPower(static_cast<wifi_power_t>(WIFI_TX_QDBM));
    if (esp_now_init() != ESP_OK) return false;
    esp_now_register_send_cb(on_sent);
    esp_now_peer_info_t peer = {};
    memcpy(peer.peer_addr, ROBOT_MAC, 6);
    peer.channel = 0;                     // follow the current (SoftAP) channel
    peer.ifidx = WIFI_IF_STA;
    return esp_now_add_peer(&peer) == ESP_OK;
}

void setup() {
    Serial.begin(115200);
    report_reset();
    Wire.begin(21, 22);
    if (!mpu.begin()) {
        Serial.println("MPU6050 bulunamadi!");
        while (1) delay(10);
    }
    if (!radio_begin()) Serial.println("ESP-NOW baslatilamadi!");
    Serial.printf("MPU6050 hazir! Glove MAC %s, robot kanal %u\n", WiFi.macAddress().c_str(), WIFI_CHANNEL);
    Serial.println("Eldiveni NOTR pozisyonda sabit tut.");
    delay(3000);

    const int samples = 200;
    float sumRoll = 0, sumPitch = 0;
    for (int i = 0; i < samples; i++) {
        float r, p;
        read_angles(r, p);
        sumRoll += r;
        sumPitch += p;
        delay(10);
    }
    baseRoll = sumRoll / samples;
    basePitch = sumPitch / samples;
    Serial.printf("Kalibrasyon tamamlandi! Referans Roll: %.1f  Pitch: %.1f\n", baseRoll, basePitch);
}

void loop() {
    float roll, pitch;
    read_angles(roll, pitch);
    float dRoll = roll - baseRoll, dPitch = pitch - basePitch;

    uint8_t c = classify(dRoll, dPitch);
    if (c != cmd) {                       // one packet per new command, then resends
        cmd = c;
        seq++;
        send(seq, cmd);
        resends_left = RESENDS - 1;
    } else if (resends_left > 0) {
        send(seq, cmd);
        resends_left--;
    } else if (millis() - last_tx >= HEARTBEAT_MS) {
        send(seq, CMD_HEARTBEAT);         // link status only, never moves the robot
    }

    if (millis() - last_print >= PRINT_MS) {
        last_print = millis();
        Serial.printf("Roll: %.1f | Pitch: %.1f | dRoll: %.1f | dPitch: %.1f | KOMUT: %s | seq %u | wifi %s | tx ok %lu fail %lu\n",
                      roll, pitch, dRoll, dPitch, CMD_NAME[cmd], seq,
                      WiFi.status() == WL_CONNECTED ? WiFi.localIP().toString().c_str() : "yok", (unsigned long)tx_ok, (unsigned long)tx_fail);
    }
    delay(LOOP_MS);
}
