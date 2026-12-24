# TCP example: sends commands to an Arduino Nano over the Pi's hotspot and shows the answers.
# TCP keeps a connection open and makes sure that everything arrives, in the right order.
# Arduino sketch: Arduino/Examples/TcpCommand
# Run: python TcpCommand.py      Stop: Ctrl+C
# Commands: led on, led off, read
import socket
import time

PORT = 5006

server = socket.socket(socket.AF_INET, socket.SOCK_STREAM)      # SOCK_STREAM = TCP
server.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)    # allows a quick restart
server.bind(("0.0.0.0", PORT))
server.listen(1)


def talk(connection):
    """Send commands until the connection is lost."""
    connection.settimeout(3)
    answers = connection.makefile("r")
    while True:
        command = input("Command (led on, led off, read): ").strip()
        if not command:
            continue
        start = time.perf_counter()
        connection.sendall((command + "\n").encode())
        answer = answers.readline()
        if not answer:
            raise ConnectionError("the Nano closed the connection")
        delay = (time.perf_counter() - start) * 1000
        print(f"  {answer.strip()}   ({delay:.1f} ms)")


try:
    while True:
        print(f"Waiting for the Nano on TCP port {PORT}...")
        connection, address = server.accept()
        print(f"Connected: {address[0]}")
        try:
            talk(connection)
        except OSError as error:        # includes a lost connection and no answer in time
            print(f"Connection lost: {error}")
        finally:
            connection.close()
except (KeyboardInterrupt, EOFError):
    print("\nStopped.")
finally:
    server.close()
