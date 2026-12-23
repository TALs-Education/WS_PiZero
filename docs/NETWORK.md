# Hotspot and USB network

After this setup, the Pi offers two connections every time it starts:

| Connection | Details | Command |
|---|---|---|
| **Its own Wi-Fi network** | Name `PiZeroNet-XXXX`, password `controllab` | `ssh pi@10.42.0.1` |
| **Network over the USB cable** | One cable for power and data | `ssh pi@10.12.194.1` |

`XXXX` is the last 4 characters of the Pi's own MAC address, for example `PiZeroNet-B352`, so each Pi has its own name.

At every start, the Pi also checks these settings. If something was changed, it restores the hotspot and the USB network. It may restart once by itself to do this.

The Pi no longer joins your normal Wi-Fi network, so it has **no internet**. Install any packages you need before the setup, or undo it first. `pizeroRestore` works without internet once the workspace is on the Pi.

**You need**

- A Pi Zero 2 W with a current Raspberry Pi OS (Trixie), SSH enabled, and connected to the same Wi-Fi as your PC
- The Pi's current Wi-Fi address, username and password. This guide uses the username `pi`; replace it if yours is different.
- A micro-USB **data** cable (many charging cables carry power only)
- Windows 10 or 11, with administrator rights to install the USB driver

Run all commands in **PowerShell on the PC**. Replace `PI_ADDRESS` with the Pi's current Wi-Fi address, for example `192.168.0.151`.

## 1. Run the setup script

If the workspace is already on the Pi, open a terminal on the Pi, run `pizeroNetwork on` and go to step 2.

Otherwise, open PowerShell in this repository's `system` folder, then copy the script to the Pi:

```powershell
scp setup_pizero.sh pi@PI_ADDRESS:
```

Run it:

```powershell
ssh -t pi@PI_ADDRESS "sudo sh setup_pizero.sh on"
```

To choose your own Wi-Fi name and password, add them at the end. The password must have 8 to 63 characters:

```powershell
ssh -t pi@PI_ADDRESS "sudo sh setup_pizero.sh on MyPi MyPassword"
```

Enter the Pi's password when asked. Nothing shows while you type. When the script finishes, the Pi shuts down, or restarts if USB was already set up. It shows the Pi's Wi-Fi name; write it down.

## 2. Connect the cable

1. If the Pi shut down, wait until the green LED stays off, then unplug it.
2. Plug the data cable into the port marked **USB**, the one nearer the middle of the board. The **PWR IN** port carries power only.
3. Plug the other end directly into the PC.
4. Wait about 2 minutes for the Pi to start.

## 3. Connect over Wi-Fi

1. On the PC, join your Pi's Wi-Fi network, **PiZeroNet-XXXX**, with the password **controllab**. Windows says there is no internet; that is expected.
2. Connect:

   ```powershell
   ssh pi@10.42.0.1
   ```

## 4. Connect over USB

### Download and install the Windows driver

You do this once per PC. Without the driver, Windows may show the Pi as **USB Serial Device (COMx)**. That COM port does not give you a terminal.

1. Open the official Raspberry Pi download page: <https://github.com/raspberrypi/rpi-usb-gadget/releases>
2. Under the newest release, open **Assets** and download **`rpi-usb-gadget-driver-setup.exe`**.
3. Optional: check the file. For release v1.0.6, this command should print `9EDF7F819CB9AFA9126CDA22B08EE91DFF119A4557F590BB4D993DAA78132C1E`:

   ```powershell
   (Get-FileHash "$env:USERPROFILE\Downloads\rpi-usb-gadget-driver-setup.exe").Hash
   ```

4. Run the file, allow it to make changes, and follow the installer.
5. Open **Device Manager > Network adapters**. You should see **Raspberry Pi USB Remote NDIS Network Device**. If not, restart the Pi (`ssh -t pi@10.42.0.1 "sudo reboot"` over Wi-Fi) and wait 2 minutes.

### Connect

```powershell
ssh pi@10.12.194.1
```

Every Pi uses the same USB address, so connect only one of them to a PC at a time.

### If the driver installer does not work

Windows includes a driver that you can select by hand:

1. In **Device Manager**, expand **Ports (COM & LPT)**.
2. Find the Pi's **USB Serial Device (COMx)**. If there are several, the Pi's is the one that disappears when the Pi is off.
3. Right-click it and choose **Update driver > Browse my computer for drivers > Let me pick from a list of available drivers on my computer**.
4. Untick **Show compatible hardware**. If a list of device types appears, choose **Network adapters**.
5. Choose **Microsoft**, then **Remote NDIS Compatible Device**. Click **Next** and accept the warning.

## Give the Pi internet for a while

The Pi can join a normal Wi-Fi network, such as your home Wi-Fi, until its next start. Connect to the Pi over **USB** first, because the hotspot turns off. Then run this on the Pi:

```bash
pizeroConnect
```

Type the number of your network and enter its password. Networks that also need a username, such as `eduroam`, are not in the list.

Restart the Pi to get the hotspot back. The Pi does not share this internet connection with the PC, and the PC should not share its own connection with the Pi.

## Problems

| Problem | What to do |
|---|---|
| **PiZeroNet-XXXX** is not in the Wi-Fi list | Wait 2 minutes after starting the Pi, then turn the PC's Wi-Fi off and on. If the hotspot cannot start, the Pi may be back on your normal Wi-Fi at its old address. |
| Nothing new appears in Device Manager | Check that the cable is in the port marked **USB**. Try another data cable, then another USB port on the PC. |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | Expected if you used a different Pi, or wrote a new image to this one. Run `ssh-keygen -R 10.42.0.1` (Wi-Fi) or `ssh-keygen -R 10.12.194.1` (USB), then connect again. |
| Connection times out | Check that the PC is on the Pi's Wi-Fi, or that the USB adapter appears in Device Manager. Turn off any VPN. |
| A keyboard or USB stick no longer works on the Pi | Expected. The Pi's USB port is now used for the PC connection. |

Show the current state (use `10.12.194.1` instead if you are connected over USB):

```powershell
ssh pi@10.42.0.1 "sh /usr/local/sbin/setup_pizero.sh status"
```

Show what the check at the last start found:

```powershell
ssh -t pi@10.42.0.1 "sudo journalctl -b -u pizero-net --no-pager"
```

## Undo

This turns off the hotspot, the USB network and the check at every start. The Pi goes back to the Wi-Fi network it used before:

```powershell
ssh -t pi@10.42.0.1 "sudo sh /usr/local/sbin/setup_pizero.sh off"
```

The Pi shuts down. Unplug it and plug it in again to start it.
