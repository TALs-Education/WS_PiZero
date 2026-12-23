# WS_PiZero

Workspace for the Pi Zero home experiment setup: a Raspberry Pi Zero 2 W with a camera, used from a PC over the Pi's own Wi-Fi or a USB cable.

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
| `CameraStream.py` | Live view in the browser, with a button to save a picture |
| `ImageProcessing.py MODE` | Live OpenCV processing in the browser: `none`, `gray`, `threshold`, `edges` or `blue` |

For the two live examples, open <http://10.42.0.1:8500> (Wi-Fi) or <http://10.12.194.1:8500> (USB) on the PC. Press Ctrl+C on the Pi to stop.

Save your own work in `~/WS_PiZero/Student`.

## Commands on the Pi

| Command | What it does |
|---|---|
| `pizeroRestore` | Resets the workspace and the virtual environment to default. Your files are first saved in `~/WS_PiZero_backups`. |
| `pizeroNetwork status` | Shows the hotspot and USB state |
| `pizeroNetwork on` | Turns on the hotspot, USB network and the check at every start |
| `PiWifiConnect` | Shows the Wi-Fi networks nearby and joins the one you pick, for example to install packages. The hotspot is off until the next start. |
| `pizeroNetwork off` | Goes back to normal Wi-Fi |
| `pizeroShutdown` | Shuts the Pi down safely; do this before unplugging it |

## Set up a new Pi (instructor)

1. Write Raspberry Pi OS (Trixie, 64-bit) to the card with Raspberry Pi Imager. Set the username to `pi`, enable SSH and enter a Wi-Fi network that has internet.
2. On the Pi, install the workspace:

   ```bash
   bash <(curl -fsSL https://raw.githubusercontent.com/TALs-Education/WS_PiZero/main/restore.sh)
   ```

3. Open a new terminal on the Pi and turn on the hotspot and USB network. The Pi then shuts down or restarts:

   ```bash
   pizeroNetwork on
   ```

## What is in this repository

| Path | Contents |
|---|---|
| `WS_PiZero/` | The files copied to `~/WS_PiZero` on the Pi |
| `restore.sh` | Installs or resets the workspace and virtual environment |
| `system/setup_pizero.sh` | Hotspot, USB network and the check at every start |
| `system/bashrc_pizero` | The `pizero` commands |
| `python_env/requirements.txt` | Extra Python packages for the virtual environment |
