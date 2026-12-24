# WS_PiZero

Workspace for the Pi Zero home experiment setup: a Raspberry Pi Zero 2 W with a Raspberry Pi Camera Module 3 Wide, used from a PC over the Pi's own Wi-Fi or a USB cable.

## Connect

| Connection | Details | Command |
|---|---|---|
| Wi-Fi | Join `PiZeroNet-XXXX`, password `controllab` | `ssh pi@10.42.0.1` |
| USB cable | Needs a Windows driver once per PC | `ssh pi@10.12.194.1` |

`XXXX` is different on every Pi. The Pi goes back to these settings every time it starts. For the driver, the first setup and problems, see [docs/NETWORK.md](docs/NETWORK.md).

## Examples

The examples are in `~/WS_PiZero/Python/Examples`. A new terminal on the Pi already has the `PiZero` virtual environment active.

```bash
cd ~/WS_PiZero/Python/Examples
python TakePhoto.py
```

| Example | What it does |
|---|---|
| `TakePhoto.py` | Saves one photo in `~/WS_PiZero/Captures` |
| `CameraStream.py` | Live view in the browser, with a button to save the current picture |
| `CameraCapture.py` | Live view with buttons that take high-resolution pictures (JPG or PNG) with your own file name |
| `ImageProcessing.py MODE` | Live OpenCV processing in the browser: `none`, `gray`, `threshold`, `edges` or `blue` |

The live examples draw the resolution, frame rate and JPEG compression on the picture. For example, `JPEG 50: 23 kB (42:1)` means quality 50, 23 kB for each picture, 42 times smaller than the uncompressed picture. Change `JPEG_QUALITY` at the top of an example to see the effect.

Run one camera example at a time. For the live examples, open <http://10.42.0.1:8500> (Wi-Fi) or <http://10.12.194.1:8500> (USB) on the PC. Press Ctrl+C on the Pi to stop.

The examples for an Arduino Nano are described [below](#wi-fi-with-an-arduino-nano).

Save your own work in `~/WS_PiZero/Student`.

## Wi-Fi with an Arduino Nano

The Pi is the server and the Arduino is the client. Each example has a sketch in `Arduino/Examples` and a Python program with the same name in `Python/Examples`.

| Example | What it does |
|---|---|
| `UdpSensor` | The Nano sends the value of pin A0 20 times per second over UDP. The Pi shows the packets per second, the lost packets and the round trip delay. |
| `TcpCommand` | You type `led on`, `led off` or `read` on the Pi, and the Nano answers over TCP. |

1. In Arduino IDE 2, install what your board needs. Allow the driver when Windows asks.

   | Board | Boards Manager | Library Manager |
   |---|---|---|
   | Nano ESP32 | **Arduino ESP32 Boards** by Arduino | nothing |
   | Nano RP2040 Connect | **Arduino Mbed OS Nano Boards** by Arduino | **WiFiNINA** |

2. Open the sketch and replace `PiZeroNet-XXXX` with the name of your Pi's hotspot.
3. Select your board and its port, and upload.
4. On the Pi, run the Python program:

   ```bash
   cd ~/WS_PiZero/Python/Examples
   python UdpSensor.py
   ```

The examples are tested with both boards. A round trip takes about 2 ms with the Nano ESP32 and about 20 ms with the Nano RP2040 Connect, which has a separate Wi-Fi chip.

If a Nano RP2040 Connect no longer responds, double-press its reset button and upload again.

## Network tools

Arduino boards with Wi-Fi, such as the Nano RP2040 Connect and Nano ESP32, can join the Pi's hotspot like any other device. In a sketch, use the Wi-Fi name and password from the table above, and `10.42.0.1` as the Pi's address.

| Task | Command on the Pi |
|---|---|
| List the devices on the hotspot | `nmap -sn 10.42.0.0/24` |
| Show signal strength and speed of each device | `/usr/sbin/iw dev wlan0 station dump` |
| Watch the traffic of one device | `sudo tcpdump -n -i wlan0 host 10.42.0.50` |
| Save traffic to open later in Wireshark on the PC | `sudo tcpdump -i wlan0 -w ~/capture.pcap` |
| Measure network speed (Pi side) | `iperf3 -s` |

Replace `10.42.0.50` with the address of your device. `tcpdump` shows traffic between a device and the Pi; it may not show traffic that two devices send directly to each other. Use these tools only on your own hotspot or home network, never on the university network.

## Commands on the Pi

| Command | What it does |
|---|---|
| `pizeroUpdate` | Gets the newest version from GitHub and keeps your files. If you changed an example that also has an update, your version is kept under a new name. Needs internet: run `pizeroConnect` first. |
| `pizeroRestore` | Resets the workspace, the virtual environment, the hotspot and the USB network to default, then restarts the Pi. Your files are first saved in `~/WS_PiZero_backups`, which keeps the newest 3 copies. |
| `pizeroNetwork status` | Shows the hotspot and USB state |
| `pizeroNetwork on` | Turns on the hotspot, USB network and the check at every start |
| `pizeroConnect` | Shows the Wi-Fi networks nearby and joins the one you pick, for example to install packages. The hotspot is off until the next start. |
| `pizeroNetwork off` | Goes back to normal Wi-Fi |
| `pizeroShutdown` | Shuts the Pi down safely; do this before unplugging it |

## Set up a new Pi (instructor)

1. Write Raspberry Pi OS (Trixie, 64-bit) to the card with Raspberry Pi Imager. Set the username to `pi`, enable SSH and enter a Wi-Fi network that has internet.
2. On the Pi, install the workspace:

   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/TALs-Education/WS_PiZero/main/restore.sh)
   ```

   This also turns on the hotspot and USB network. The Pi then shuts down.

3. Connect the USB cable and start the Pi, as described in [docs/NETWORK.md](docs/NETWORK.md#2-connect-the-cable).

To set up many Pis, prepare one and copy its card as an image: see [imaging/IMAGING.md](imaging/IMAGING.md).

## What is in this repository

| Path | Contents |
|---|---|
| `WS_PiZero/` | The files copied to `~/WS_PiZero` on the Pi |
| `restore.sh` | Installs or resets the workspace and virtual environment |
| `system/setup_pizero.sh` | Hotspot, USB network and the check at every start |
| `system/bash_aliases` | The commands above, added to `~/.bash_aliases` |
| `system/bashrc_pizero` | Starts the virtual environment in every new terminal |
| `imaging/` | Makes an SD-card image over USB, for many Pis |
| `python_env/requirements.txt` | Extra Python packages for the virtual environment |
