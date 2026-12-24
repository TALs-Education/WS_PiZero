# UDP example: receives sensor values from an Arduino Nano over the Pi's hotspot.
# UDP is fast and simple, but it does not check that a packet arrives. The packets are
# numbered, so this program can count the lost ones.
# Arduino sketch: Arduino/Examples/UdpSensor
# Run: python UdpSensor.py      Stop: Ctrl+C
import socket
import time

PORT = 5005

sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)     # SOCK_DGRAM = UDP
sock.bind(("0.0.0.0", PORT))
sock.settimeout(2)
print(f"Waiting for UDP packets on port {PORT}...")

last_number = None
received = lost = 0
start = time.monotonic()

try:
    while True:
        try:
            data, address = sock.recvfrom(100)
        except socket.timeout:
            print("No packets. Is the Nano connected to the hotspot?")
            last_number, received, lost, start = None, 0, 0, time.monotonic()
            continue

        try:
            number, value, round_trip = data.decode().split(",")
            number = int(number)
        except ValueError:
            print(f"Unknown packet from {address[0]}: {data}")
            continue
        sock.sendto(str(number).encode(), address)      # answer, so the Nano can measure the delay

        if last_number is not None and number > last_number:
            lost += number - last_number - 1
        last_number = number
        received += 1

        elapsed = time.monotonic() - start
        if elapsed >= 1:
            print(f"{address[0]}  A0: {value:>4}  {received / elapsed:5.1f} packets/s  "
                  f"lost: {lost}  round trip: {round_trip} ms")
            received = lost = 0
            start = time.monotonic()
except KeyboardInterrupt:
    print("\nStopped.")
finally:
    sock.close()
