// UDP example: sends a sensor value to the Pi 20 times per second.
// UDP is fast and simple, but it does not check that a packet arrives.
//
// Boards: Arduino Nano ESP32, Nano RP2040 Connect (needs the WiFiNINA library)
// On the Pi run: python UdpSensor.py
//
// Packet to the Pi:  number,A0 value,round trip in milliseconds     e.g. 125,2048,3.42
// Answer of the Pi:  number                                          e.g. 125

#if defined(ARDUINO_ARCH_ESP32)
#include <WiFi.h>
#else
#include <WiFiNINA.h>
#endif
#include <WiFiUdp.h>

const char WIFI_NAME[] = "PiZeroNet-XXXX";      // the name of your Pi's hotspot
const char WIFI_PASSWORD[] = "controllab";
const IPAddress PI_ADDRESS(10, 42, 0, 1);
const int PORT = 5005;
const unsigned long PERIOD_US = 50000;          // 50 ms = 20 packets per second

WiFiUDP udp;
unsigned long number = 0;
unsigned long sentTime = 0;                     // when the last packet was sent, in microseconds
float roundTrip = 0;                            // milliseconds

void connectWiFi() {
  while (WiFi.status() != WL_CONNECTED) {
    Serial.print("Connecting to ");
    Serial.println(WIFI_NAME);
    WiFi.begin(WIFI_NAME, WIFI_PASSWORD);
    for (int i = 0; i < 20 && WiFi.status() != WL_CONNECTED; i++) delay(500);
  }
#if defined(ARDUINO_ARCH_ESP32)
  WiFi.setSleep(false);                         // no Wi-Fi power saving: shorter delays
#else
  WiFi.noLowPowerMode();
#endif
  Serial.print("Connected, my address is ");
  Serial.println(WiFi.localIP());
  udp.begin(PORT);
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  analogReadResolution(12);                     // values from 0 to 4095
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) connectWiFi();

  // Send a packet every PERIOD_US
  if (micros() - sentTime >= PERIOD_US) {
    number++;
    int value = analogRead(A0);
    sentTime = micros();
    udp.beginPacket(PI_ADDRESS, PORT);
    udp.print(number);
    udp.print(',');
    udp.print(value);
    udp.print(',');
    udp.print(roundTrip, 2);
    udp.endPacket();
    digitalWrite(LED_BUILTIN, number / 10 % 2); // blinks while sending
  }

  // Read the answer of the Pi and measure how long it took
  if (udp.parsePacket() > 0) {
    char text[16];
    int length = udp.read(text, sizeof(text) - 1);
    text[max(length, 0)] = 0;
    if (strtoul(text, NULL, 10) == number) roundTrip = (micros() - sentTime) / 1000.0;
  }
}
