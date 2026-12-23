# Live camera view in a web browser, with a button that saves the current picture.
# Run: python CameraStream.py      Stop: Ctrl+C
# Then open on the PC:  http://10.42.0.1:8500    (Pi hotspot)
#                  or:  http://10.12.194.1:8500  (USB cable)
import io
from datetime import datetime
from pathlib import Path
from threading import Condition

from flask import Flask, Response
from picamera2 import Picamera2
from picamera2.encoders import MJPEGEncoder
from picamera2.outputs import FileOutput

SIZE = (768, 432)
FPS = 20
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


class LatestFrame(io.BufferedIOBase):
    """Keeps only the newest JPEG picture from the camera."""

    def __init__(self):
        self.jpeg = None
        self.new_frame = Condition()

    def write(self, data):
        with self.new_frame:
            self.jpeg = bytes(data)
            self.new_frame.notify_all()
        return len(data)

    def wait(self):
        """Return the next picture, or None if the camera sends nothing for 5 seconds."""
        with self.new_frame:
            return self.jpeg if self.new_frame.wait(timeout=5) else None


latest = LatestFrame()
app = Flask(__name__)


@app.route("/")
def index():
    return PAGE


@app.route("/stream")
def stream():
    def frames():
        while True:
            jpeg = latest.wait()
            if jpeg is None:
                print("No picture from the camera. Check the ribbon cable.")
                return
            yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + jpeg + b"\r\n"

    return Response(frames(), mimetype="multipart/x-mixed-replace; boundary=frame")


@app.route("/save", methods=["POST"])
def save():
    jpeg = latest.wait()
    if jpeg is None:
        return "No picture from the camera. Check the ribbon cable."
    FOLDER.mkdir(parents=True, exist_ok=True)
    path = FOLDER / f"stream_{datetime.now():%Y%m%d_%H%M%S_%f}.jpg"
    path.write_bytes(jpeg)
    return f"Saved {path}"


picam2 = Picamera2()
picam2.configure(picam2.create_video_configuration(main={"size": SIZE}, controls={"FrameRate": FPS}))
picam2.start_recording(MJPEGEncoder(), FileOutput(latest))   # uses the Pi's video hardware
if "AfMode" in picam2.camera_controls:      # cameras with autofocus, such as Camera Module 3
    picam2.set_controls({"AfMode": 2})       # 2 = focus continuously
try:
    app.run(host="0.0.0.0", port=PORT, threaded=True)
finally:
    picam2.stop_recording()
