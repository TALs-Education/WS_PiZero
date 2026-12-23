# Live camera view in a web browser, with an OpenCV overlay that shows the resolution,
# frame rate and JPEG compression, and a button that saves the current picture.
# Run: python CameraStream.py      Stop: Ctrl+C
# Then open on the PC:  http://10.42.0.1:8500    (Pi hotspot)
#                  or:  http://10.12.194.1:8500  (USB cable)
import time
from datetime import datetime
from pathlib import Path
from threading import Condition, Thread

import cv2
from flask import Flask, Response
from picamera2 import Picamera2

SIZE = (768, 432)
MAX_FPS = 30
JPEG_QUALITY = 50       # 1 to 100: lower = smaller pictures, but less detail
PORT = 8500
FOLDER = Path.home() / "WS_PiZero" / "Captures"

PAGE = """<!doctype html>
<title>Pi Zero camera</title>
<body style="font-family: sans-serif; text-align: center">
<h2>Pi Zero camera</h2>
<img src="/stream" style="max-width: 100%"><br><br>
<button onclick="fetch('/save', {method: 'POST'}).then(r => r.text())
    .then(t => document.getElementById('msg').textContent = t)">Save picture</button>
<p id="msg"></p>
"""


def draw_text(image, text):
    """Green text with a black outline, readable on any background."""
    for color, thickness in ((0, 0, 0), 4), ((0, 255, 0), 1):
        cv2.putText(image, text, (10, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.6, color, thickness, cv2.LINE_AA)


class Camera:
    """Reads the camera in the background and keeps only the newest picture."""

    def __init__(self):
        self.image = None       # picture without overlay, for saving
        self.jpeg = None        # compressed picture with overlay, for the stream
        self.new_picture = Condition()
        self.picam2 = Picamera2()
        # picamera2 calls this format RGB888, but the array is in OpenCV's BGR order
        self.picam2.configure(self.picam2.create_video_configuration(
            main={"format": "RGB888", "size": SIZE}, controls={"FrameRate": MAX_FPS}))
        self.picam2.start()
        if "AfMode" in self.picam2.camera_controls:     # cameras with autofocus, such as Camera Module 3
            self.picam2.set_controls({"AfMode": 2})     # 2 = focus continuously
        Thread(target=self.run, daemon=True).start()

    def run(self):
        fps = 0.0
        jpeg_size = 0
        last_time = time.monotonic()
        while True:
            image = self.picam2.capture_array()

            now = time.monotonic()
            fps = 0.9 * fps + 0.1 / (now - last_time)       # smoothed, so the number is easy to read
            last_time = now

            shown = image.copy()
            text = f"Res: {SIZE[0]}x{SIZE[1]} | FPS: {fps:.1f}"
            if jpeg_size:       # size of the previous picture; this one is not compressed yet
                text += f" | JPEG {JPEG_QUALITY}: {jpeg_size / 1024:.0f} kB ({image.nbytes / jpeg_size:.0f}:1)"
            draw_text(shown, text)
            ok, jpeg = cv2.imencode(".jpg", shown, [cv2.IMWRITE_JPEG_QUALITY, JPEG_QUALITY])
            if not ok:
                continue
            jpeg_size = len(jpeg)

            with self.new_picture:
                self.image = image
                self.jpeg = jpeg.tobytes()
                self.new_picture.notify_all()

    def wait(self):
        """Wait for the next picture. False if the camera sends nothing for 5 seconds."""
        with self.new_picture:
            return self.new_picture.wait(timeout=5)


camera = Camera()
app = Flask(__name__)


@app.route("/")
def index():
    return PAGE


@app.route("/stream")
def stream():
    def frames():
        while camera.wait():
            yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + camera.jpeg + b"\r\n"
        print("No picture from the camera. Check the ribbon cable.")

    return Response(frames(), mimetype="multipart/x-mixed-replace; boundary=frame")


@app.route("/save", methods=["POST"])
def save():
    if not camera.wait():
        return "No picture from the camera. Check the ribbon cable."
    FOLDER.mkdir(parents=True, exist_ok=True)
    path = FOLDER / f"stream_{datetime.now():%Y%m%d_%H%M%S_%f}.jpg"
    cv2.imwrite(str(path), camera.image, [cv2.IMWRITE_JPEG_QUALITY, 95])
    return f"Saved {path}"


try:
    app.run(host="0.0.0.0", port=PORT, threaded=True)
finally:
    camera.picam2.stop()
