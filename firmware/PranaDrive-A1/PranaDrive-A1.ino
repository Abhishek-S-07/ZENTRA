#include <WiFi.h>
#include <PubSubClient.h>
#include <Wire.h>
#include <BLEDevice.h>
#include <BLEServer.h>
#include <BLEUtils.h>
#include <BLE2902.h>
#include "MAX30105.h"
#include "heartRate.h"
#include <Adafruit_GFX.h>
#include <Adafruit_SSD1306.h>

// ==================== USER CONFIGURATION ====================
const char* WIFI_SSID     = "YOUR_WIFI_SSID";
const char* WIFI_PASS     = "YOUR_WIFI_PASSWORD";
const char* MQTT_BROKER   = "10.103.55.65";         // From PranaDrive prompt
const int   MQTT_PORT   = 1883;

const char* CLIENT_ID    = "PranaNode1-A1";
const char* VITALS_TOPIC = "pranalink/ambulance/A1/vitals";
const char* REQ_TOPIC    = "pranalink/corridor/J1/request";

// Frozen BLE UUIDs (matches PranaDrive Flutter app)
#define BLE_DEVICE_NAME    "PranaDrive-A1"
#define SERVICE_UUID       "4fafc201-1fb5-459e-8fcc-c5c9c331914b"
#define VITALS_CHAR_UUID   "beb5483e-36e1-4688-b7f5-ea07361b26a8"
#define BUZZER_CHAR_UUID   "beb5483e-36e1-4688-b7f5-ea07361b26a9"

const float AMB_LAT = 13.0517f;
const float AMB_LON = 80.2517f;
const unsigned long PUB_INTERVAL_MS = 2000;
// ============================================================

// ==================== FROZEN PINOUTS ========================
#define I2C_SDA        21
#define I2C_SCL        22
#define BUZZER_PIN     25
#define TRIAGE_BTN_PIN 26   // INPUT_PULLUP -> cycles Triage 1 / 2
#define SIGNAL_BTN_PIN 27   // INPUT_PULLUP -> sends Signal Clearance Request

#define SCREEN_WIDTH   128
#define SCREEN_HEIGHT  64
#define OLED_ADDR      0x3C
// ============================================================

WiFiClient wifiClient;
PubSubClient mqtt(wifiClient);
MAX30105 maxSensor;
Adafruit_SSD1306 display(SCREEN_WIDTH, SCREEN_HEIGHT, &Wire, -1);

BLECharacteristic* pVitalsChar = nullptr;
bool bleConnected = false;
bool oldBleConnected = false;
volatile bool buzzerReqFromBle = false;

bool maxOk  = false;
bool oledOk = false;

// Heart rate tracking (lightweight, stable alongside BLE + Wi-Fi)
const byte RATE_SIZE = 4;
byte rates[RATE_SIZE];
byte rateSpot = 0;
long lastBeat = 0;
float beatsPerMinute = 0;
int   beatAvg = 0;
int   spo2Est = 0;
float perfusionIdx = 0.0f;
bool  fingerPresent = false;

int triageLevel = 1;
unsigned long lastPubMs       = 0;
unsigned long lastMqttReconnectMs = 0;
unsigned long lastWifiAttemptMs = 0;
unsigned long lastTriageMs    = 0;
unsigned long lastSignalMs    = 0;
bool lastSignalReqSent        = false;
bool wifiConnectStarted       = false;
bool wifiWasConnected         = false;

void beep(int ms) {
  digitalWrite(BUZZER_PIN, HIGH);
  delay(ms);
  digitalWrite(BUZZER_PIN, LOW);
}

// -------------------- BLE Callbacks -------------------------
class ServerCallbacks : public BLEServerCallbacks {
  void onConnect(BLEServer* pServer) override {
    bleConnected = true;
    Serial.println("[BLE] PranaDrive connected!");
  }
  void onDisconnect(BLEServer* pServer) override {
    bleConnected = false;
    Serial.println("[BLE] PranaDrive disconnected.");
  }
};

class BuzzerCallbacks : public BLECharacteristicCallbacks {
  void onWrite(BLECharacteristic* pCharacteristic) override {
    // Any write from PranaDrive triggers a short confirmation pulse
    buzzerReqFromBle = true;
    Serial.println("[BLE] Buzzer confirmation pulse requested.");
  }
};

void initBLE() {
  BLEDevice::init(BLE_DEVICE_NAME);
  BLEServer* pServer = BLEDevice::createServer();
  pServer->setCallbacks(new ServerCallbacks());

  BLEService* pService = pServer->createService(SERVICE_UUID);

  pVitalsChar = pService->createCharacteristic(
    VITALS_CHAR_UUID,
    BLECharacteristic::PROPERTY_READ | BLECharacteristic::PROPERTY_NOTIFY
  );
  pVitalsChar->addDescriptor(new BLE2902());

  BLECharacteristic* pBuzzerChar = pService->createCharacteristic(
    BUZZER_CHAR_UUID,
    BLECharacteristic::PROPERTY_WRITE | BLECharacteristic::PROPERTY_WRITE_NR
  );
  pBuzzerChar->setCallbacks(new BuzzerCallbacks());

  pService->start();

  BLEAdvertising* pAdvertising = BLEDevice::getAdvertising();
  // Keep the 128-bit service UUID in the primary advertisement and put the
  // full device name in scan response data (both fields do not fit together
  // in a legacy 31-byte advertisement packet).
  BLEAdvertisementData advertisementData;
  advertisementData.setCompleteServices(BLEUUID(SERVICE_UUID));
  BLEAdvertisementData scanResponseData;
  scanResponseData.setName(BLE_DEVICE_NAME);
  pAdvertising->setAdvertisementData(advertisementData);
  pAdvertising->setScanResponseData(scanResponseData);
  pAdvertising->setScanResponse(true);
  pAdvertising->setMinPreferred(0x06);
  pAdvertising->setMaxPreferred(0x12);
  BLEDevice::startAdvertising();
  Serial.println("[BLE] Advertising as PranaDrive-A1");
  Serial.print("[BLE] MAC: ");
  Serial.println(BLEDevice::getAddress().toString().c_str());
}

// -------------------- Wi-Fi & MQTT --------------------------
void startWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.setSleep(false);  // Needed for reliable BLE + Wi-Fi coexistence
  WiFi.setAutoReconnect(true);
  WiFi.begin(WIFI_SSID, WIFI_PASS);
  lastWifiAttemptMs = millis();
  wifiConnectStarted = true;

  Serial.println("Starting Wi-Fi connection (BLE remains active).");
}

void serviceWiFi() {
  if (WiFi.status() == WL_CONNECTED) {
    if (!wifiWasConnected) {
      wifiWasConnected = true;
      Serial.print("Wi-Fi connected! IP: ");
      Serial.println(WiFi.localIP());
    }
    return;
  }

  wifiWasConnected = false;
  const unsigned long now = millis();
  if (!wifiConnectStarted || now - lastWifiAttemptMs >= 15000) {
    // WiFi.begin() starts the station connection asynchronously; never wait
    // for association here, so BLE notifications continue from loop().
    WiFi.begin(WIFI_SSID, WIFI_PASS);
    lastWifiAttemptMs = now;
    wifiConnectStarted = true;
    Serial.println("Wi-Fi unavailable; retry started, BLE remains active.");
  }
}

void ensureMQTT() {
  if (mqtt.connected()) return;
  if (WiFi.status() != WL_CONNECTED) {
    return;
  }

  unsigned long now = millis();
  if (now - lastMqttReconnectMs < 5000) return;
  lastMqttReconnectMs = now;

  Serial.print("Connecting MQTT ");
  Serial.print(MQTT_BROKER);
  Serial.print("...");
  if (mqtt.connect(CLIENT_ID)) {
    Serial.println(" CONNECTED!");
  } else {
    Serial.print(" failed, rc=");
    Serial.println(mqtt.state());
  }
}

// -------------------- OLED ----------------------------------
void updateOLED() {
  if (!oledOk) return;
  display.clearDisplay();
  display.setTextSize(1);
  display.setTextColor(SSD1306_WHITE);

  display.setCursor(0, 0);
  display.print(bleConnected ? "BLE:OK " : "BLE:-- ");
  display.print(mqtt.connected() ? "MQ:OK " : "MQ:-- ");
  display.print("T");
  display.println(triageLevel);

  display.setCursor(0, 14);
  display.println("Indicative Only");

  display.setTextSize(2);
  display.setCursor(0, 28);
  if (fingerPresent) {
    display.print("HR ");
    display.println(beatAvg);
    display.setCursor(0, 46);
    display.print("O2 ");
    display.print(spo2Est);
    display.print("%");
  } else {
    display.setTextSize(1);
    display.println("Place finger on");
    display.println("MAX30102 sensor...");
  }

  if (lastSignalReqSent) {
    display.setTextSize(1);
    display.setCursor(88, 56);
    display.print("REQ!");
  }

  display.display();
}

// -------------------- Signal Request & Buttons --------------
void sendSignalClearanceRequest() {
  lastSignalReqSent = true;
  beep(120);

  const char* reqPayload =
    "{\"ambulance_id\":\"108-TN01\",\"junction_id\":\"J1\",\"triage_level\":1,\"requested_by\":\"Node1-Button\",\"hold_seconds\":60}";

  Serial.print("REQ -> ");
  Serial.println(reqPayload);

  if (mqtt.connected()) {
    mqtt.publish(REQ_TOPIC, reqPayload, false);
  }
}

void pollButtons() {
  unsigned long now = millis();

  if (buzzerReqFromBle) {
    buzzerReqFromBle = false;
    beep(100);
  }

  if (digitalRead(TRIAGE_BTN_PIN) == LOW && (now - lastTriageMs) > 400) {
    lastTriageMs = now;
    triageLevel = (triageLevel == 1) ? 2 : 1;
    beep(60);
    Serial.print("[BTN 26] Triage -> ");
    Serial.println(triageLevel);
  }

  if (digitalRead(SIGNAL_BTN_PIN) == LOW && (now - lastSignalMs) > 600) {
    lastSignalMs = now;
    sendSignalClearanceRequest();
  }
}

// -------------------- Pulse Sensor --------------------------
void samplePulseSensor() {
  if (!maxOk) return;

  long irValue = maxSensor.getIR();
  long redValue = maxSensor.getRed();

  if (irValue < 50000) {
    fingerPresent = false;
    beatAvg = 0;
    spo2Est = 0;
    perfusionIdx = 0.0f;
    return;
  }

  fingerPresent = true;
  perfusionIdx = constrain((float)irValue / 100000.0f, 0.4f, 5.0f);

  if (irValue > 0 && redValue > 0) {
    float ratio = (float)redValue / (float)irValue;
    int est = (int)roundf(110.0f - 18.0f * ratio);
    spo2Est = constrain(est, 85, 99);
  }

  if (checkForBeat(irValue)) {
    long delta = millis() - lastBeat;
    lastBeat = millis();
    if (delta > 0) {
      beatsPerMinute = 60.0f / (delta / 1000.0f);
      if (beatsPerMinute > 40 && beatsPerMinute < 180) {
        rates[rateSpot++] = (byte)beatsPerMinute;
        rateSpot %= RATE_SIZE;
        beatAvg = 0;
        for (byte x = 0; x < RATE_SIZE; x++) beatAvg += rates[x];
        beatAvg /= RATE_SIZE;
      }
    }
  }
}

// ==================== SETUP =================================
void setup() {
  Serial.begin(115200);
  delay(200);

  pinMode(BUZZER_PIN, OUTPUT);
  pinMode(TRIAGE_BTN_PIN, INPUT_PULLUP);
  pinMode(SIGNAL_BTN_PIN, INPUT_PULLUP);

  Wire.begin(I2C_SDA, I2C_SCL);
  Wire.setClock(100000);
  Wire.setTimeOut(50);

  if (display.begin(SSD1306_SWITCHCAPVCC, OLED_ADDR)) {
    oledOk = true;
    display.clearDisplay();
    display.setTextSize(1);
    display.setTextColor(SSD1306_WHITE);
    display.setCursor(0, 16);
    display.println("PranaDrive-A1 Boot...");
    display.display();
  } else {
    Serial.println("WARNING: SSD1306 OLED not found at 0x3C");
  }

  if (maxSensor.begin(Wire, I2C_SPEED_STANDARD)) {
    maxOk = true;
    maxSensor.setup();
    maxSensor.setPulseAmplitudeRed(0x1F);
    maxSensor.setPulseAmplitudeGreen(0);
    Serial.println("MAX3010x ready.");
  } else {
    Serial.println("WARNING: MAX3010x not found on I2C 21/22");
  }

  initBLE();
  startWiFi();

  mqtt.setServer(MQTT_BROKER, MQTT_PORT);
  mqtt.setKeepAlive(60);
  mqtt.setSocketTimeout(1);
  mqtt.setBufferSize(256);

  beep(80);
  Serial.println("Node 1 (BLE + WiFi/MQTT) ready.");
}

// ==================== LOOP ==================================
void loop() {
  pollButtons();
  serviceWiFi();
  ensureMQTT();
  mqtt.loop();
  samplePulseSensor();

  // Restart BLE advertising automatically if PranaDrive disconnects
  if (!bleConnected && oldBleConnected) {
    BLEDevice::startAdvertising();
    oldBleConnected = bleConnected;
  }
  if (bleConnected && !oldBleConnected) {
    oldBleConnected = bleConnected;
  }

  unsigned long now = millis();
  if (now - lastPubMs >= PUB_INTERVAL_MS) {
    lastPubMs = now;
    updateOLED();

    char payload[180];
    snprintf(
      payload,
      sizeof(payload),
      "{\"hr\":%d,\"spo2\":%d,\"perfusion\":%.1f,\"triage\":%d,\"lat\":%.4f,\"lon\":%.4f}",
      fingerPresent ? beatAvg : 0,
      fingerPresent ? spo2Est : 0,
      perfusionIdx,
      triageLevel,
      AMB_LAT,
      AMB_LON
    );

    Serial.print("PUB -> ");
    Serial.println(payload);

    // 1. Send live vitals to PranaDrive over BLE
    if (bleConnected && pVitalsChar != nullptr) {
      pVitalsChar->setValue(payload);
      pVitalsChar->notify();
    }

    // 2. Simultaneously send live vitals to PranaGrid over MQTT
    if (mqtt.connected()) {
      mqtt.publish(VITALS_TOPIC, payload, false);
    }

    lastSignalReqSent = false;
  }
}
