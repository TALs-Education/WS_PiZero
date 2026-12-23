# Make an SD-card image over USB

One Pi Zero is set up and tested, and its card is copied to the other Pis as an image. The image is made on the Pi and copied to the PC over the USB cable, so the card stays in the Pi.

**You need**

- The finished Pi, connected over USB (`ssh pi@10.12.194.1`), with at least 10 GB free
- About 10 GB free on the PC, and [Raspberry Pi Imager](https://www.raspberrypi.com/software/)
- SD cards of 16 GB or more, and a card reader

Run all commands in PowerShell on the PC.

## 1. Make the image

Get the newest version first (`pizeroUpdate`), and test the Pi. Then:

```powershell
ssh -t pi@10.12.194.1 "sudo bash ~/.pizero_restore/WS_PiZero/imaging/make_image.sh"
```

Do not use the Pi while this runs. It must end with `IMAGE READY`. The Pi itself is not changed.

| In the image | |
|---|---|
| **Same as on this Pi** | System, workspace, `PiZero` environment, commands, `pi` login password, hotspot password |
| **Different on every Pi** | Hotspot name (`PiZeroNet-XXXX`), SSH keys, machine ID |
| **Removed** | Other Wi-Fi networks and passwords, authorized PCs, student files, pictures, backups, logs |

## 2. Copy it to the PC

```powershell
scp "pi@10.12.194.1:PiZeroImage/*" .
```

Compare the two checksums. The first command must print the same letters and digits as the second:

```powershell
(Get-FileHash pizero_*.img).Hash.ToLower()
```

```powershell
Get-Content pizero_*.sha256
```

Then delete the image from the Pi:

```powershell
ssh pi@10.12.194.1 "rm -r ~/PiZeroImage"
```

## 3. Write a card

1. Open Raspberry Pi Imager and choose **Raspberry Pi Zero 2 W**.
2. For the operating system, choose **Use custom** and select the `.img` file.
3. Choose the SD card. Check its size, so you don't pick the wrong drive.
4. If Imager asks about OS customisation, choose **No**. The image already has all settings.
5. Write the card. If Windows offers to format it afterwards, choose **Cancel**.

## 4. First start

Put the card in a Pi Zero and connect the USB cable. The first start takes longer, because the card grows to its full size and gets its own SSH keys. Wait about 3 minutes, then check it:

```powershell
ssh-keygen -R 10.12.194.1
```

```powershell
ssh pi@10.12.194.1 "cat /var/log/pizero-firstboot.log; df -h /; sh /usr/local/sbin/setup_pizero.sh status"
```

The log must show three lines that start with `OK`. The size must be close to the size of the card, and the hotspot and USB must be `ON`.
