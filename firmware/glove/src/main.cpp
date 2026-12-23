// Glove: MPU6050 tilt -> five commands -> ESP-NOW L1 {seq, cmd} to the robot (docs/interfaces.md).
#include <Adafruit_MPU6050.h>
#include <Preferences.h>
#include <Adafruit_Sensor.h>
#include <WiFi.h>
#include <Wire.h>
#include <esp_now.h>
#include <esp_task_wdt.h>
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
static const uint32_t CMD_RETRY_MS = 800;    // keep resending an unacked command this long (< robot SEQ_FORGET_MS 1000)
static const uint32_t WIFI_REJOIN_MS = 5000; // not joined this long: restart the join (robot rebooted, AP lost)
static const uint32_t IMU_RETRY_MS = 1000;
static const int IMU_BAD_LIMIT = 3;          // implausible reads in a row before the IMU counts as lost
static const uint32_t WDT_S = 3;             // loop stuck this long: reboot
static const int8_t WIFI_TX_QDBM = 34;     // 8.5 dBm (0.25 dBm units): robot is close, smaller spikes on the battery

Adafruit_MPU6050 mpu;
float baseRoll = 0, basePitch = 0;
uint8_t seq = 0, cmd = CMD_STOP;
int resends_left = 0;
uint32_t last_tx = 0, last_print = 0;
volatile uint32_t tx_ok = 0, tx_fail = 0;
volatile bool cmd_acked = true;            // robot MAC-acked at least one copy of the current command
volatile bool sending_cmd = false;         // the packet in flight is a command, not a heartbeat
uint32_t cmd_ms = 0, wifi_lost_ms = 0, imu_retry_ms = 0;
uint32_t rejoins = 0, imu_losses = 0;
int imu_bad = 0;
bool imu_ok = true;

void on_sent(const uint8_t *, esp_now_send_status_t st) {
    bool ok = st == ESP_NOW_SEND_SUCCESS;
    ok ? tx_ok++ : tx_fail++;
    if (ok && sending_cmd) cmd_acked = true;
}

// False when the accelerometer reads nothing like gravity (unplugged, I2C stuck): zeros would read as a tilt.
bool read_angles(float &roll, float &pitch) {
    sensors_event_t a, g, t;
    mpu.getEvent(&a, &g, &t);
    float x = a.acceleration.x, y = a.acceleration.y, z = a.acceleration.z;
    float mag = sqrt(x * x + y * y + z * z);
    roll = atan2(y, z) * 180.0 / PI;
    pitch = atan2(-x, sqrt(y * y + z * z)) * 180.0 / PI;
    return mag > 4.0f && mag < 16.0f;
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
    sending_cmd = c != CMD_HEARTBEAT;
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

// Auto-reconnect gives up after some failures (e.g. the robot rebooted mid-handshake): restart the join ourselves.
void keep_wifi() {
    if (WiFi.status() == WL_CONNECTED) {
        wifi_lost_ms = 0;
        return;
    }
    uint32_t now = millis();
    if (wifi_lost_ms == 0) wifi_lost_ms = now;
    if (now - wifi_lost_ms < WIFI_REJOIN_MS) return;
    Serial.println("wifi: robot AP not joined, rejoining");
    WiFi.disconnect();
    WiFi.begin(AP_SSID, AP_PASSWORD, WIFI_CHANNEL);
    wifi_lost_ms = now;
    rejoins++;
}

void setup() {
    Serial.begin(115200);
    report_reset();
    Wire.begin(21, 22);
    while (!mpu.begin()) {                // keep trying: a loose wire may come back
        Serial.println("MPU6050 bulunamadi! tekrar deneniyor");
        delay(IMU_RETRY_MS);
    }
    if (!radio_begin()) Serial.println("ESP-NOW baslatilamadi!");
    Serial.printf("MPU6050 hazir! Glove MAC %s, robot kanal %u\n", WiFi.macAddress().c_str(), WIFI_CHANNEL);
    Serial.println("Eldiveni NOTR pozisyonda sabit tut.");
    delay(3000);

    const int samples = 200;
    float sumRoll = 0, sumPitch = 0;
    for (int i = 0; i < samples; i++) {
        float r, p;
        while (!read_angles(r, p)) delay(10);
        sumRoll += r;
        sumPitch += p;
        delay(10);
    }
    baseRoll = sumRoll / samples;
    basePitch = sumPitch / samples;
    Serial.printf("Kalibrasyon tamamlandi! Referans Roll: %.1f  Pitch: %.1f\n", baseRoll, basePitch);
    esp_task_wdt_init(WDT_S, true);       // a hung loop reboots instead of leaving the glove silent
    esp_task_wdt_add(NULL);
}

void loop() {
    esp_task_wdt_reset();
    keep_wifi();
    float roll = 0, pitch = 0;
    if (read_angles(roll, pitch)) {
        imu_bad = 0;
        imu_ok = true;
    } else if (++imu_bad >= IMU_BAD_LIMIT) {
        if (imu_ok) imu_losses++, Serial.println("MPU6050 okunamiyor: DUR gonderiliyor");
        imu_ok = false;
        if (millis() - imu_retry_ms >= IMU_RETRY_MS) {   // re-init in case it was unplugged and replugged
            imu_retry_ms = millis();
            mpu.begin();
        }
    }
    float dRoll = roll - baseRoll, dPitch = pitch - basePitch;

    uint8_t c = imu_ok ? classify(dRoll, dPitch) : CMD_STOP;   // no trusted tilt: stop, never guess
    if (imu_bad > 0 && imu_ok) c = cmd;   // one odd read: keep the last command until it counts as lost
    if (c != cmd) {                       // one packet per new command, then resends
        cmd = c;
        seq++;
        cmd_acked = false;
        cmd_ms = millis();
        send(seq, cmd);
        resends_left = RESENDS - 1;
    } else if (resends_left > 0 || (!cmd_acked && millis() - cmd_ms < CMD_RETRY_MS)) {
        send(seq, cmd);                   // same seq: the robot applies it once
        if (resends_left > 0) resends_left--;
    } else if (millis() - last_tx >= HEARTBEAT_MS) {
        send(seq, CMD_HEARTBEAT);         // link status only, never moves the robot
    }

    if (millis() - last_print >= PRINT_MS) {
        last_print = millis();
        Serial.printf("Roll: %.1f | Pitch: %.1f | dRoll: %.1f | dPitch: %.1f | KOMUT: %s | seq %u | wifi %s | tx ok %lu fail %lu | rejoin %lu | imu %s\n",
                      roll, pitch, dRoll, dPitch, CMD_NAME[cmd], seq,
                      WiFi.status() == WL_CONNECTED ? WiFi.localIP().toString().c_str() : "yok", (unsigned long)tx_ok, (unsigned long)tx_fail,
                      (unsigned long)rejoins, imu_ok ? "ok" : "YOK");
    }
    delay(LOOP_MS);
}
