// TCP example: receives commands from the Pi and answers each one.
// TCP keeps a connection open and makes sure that everything arrives, in the right order.
//
// Boards: Arduino Nano ESP32, Nano RP2040 Connect (needs the WiFiNINA library)
// On the Pi run: python TcpCommand.py
//
// Commands, one per line:  led on, led off, read      "read" answers with the value of A0

#if defined(ARDUINO_ARCH_ESP32)
#include <WiFi.h>
#else
#include <WiFiNINA.h>
#endif

const char WIFI_NAME[] = "PiZeroNet-XXXX";      // the name of your Pi's hotspot
const char WIFI_PASSWORD[] = "controllab";
const IPAddress PI_ADDRESS(10, 42, 0, 1);
const int PORT = 5006;

WiFiClient client;
String line;                                    // the command received so far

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
}

String answer(const String &command) {
  if (command == "led on") {
    digitalWrite(LED_BUILTIN, HIGH);
    return "ok";
  }
  if (command == "led off") {
    digitalWrite(LED_BUILTIN, LOW);
    return "ok";
  }
  if (command == "read") return String(analogRead(A0));
  return "unknown command";
}

void setup() {
  Serial.begin(115200);
  pinMode(LED_BUILTIN, OUTPUT);
  analogReadResolution(12);                     // values from 0 to 4095
}

void loop() {
  if (WiFi.status() != WL_CONNECTED) connectWiFi();

  if (!client.connected()) {
    client.stop();
    line = "";
    Serial.println("Connecting to the program on the Pi...");
    if (!client.connect(PI_ADDRESS, PORT)) {
      delay(1000);                              // TcpCommand.py is not running yet
      return;
    }
    Serial.println("Connected to the Pi");
  }

  // Collect characters until the end of the line, then answer
  while (client.available()) {
    char c = client.read();
    if (c == '\n') {
      line.trim();
      String reply = answer(line);
      client.print(reply + "\n");
      Serial.println(line + " -> " + reply);
      line = "";
    } else if (line.length() < 50) {
      line += c;
    }
  }
}
