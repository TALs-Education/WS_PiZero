# Live view plus high-resolution pictures.
# The live view is small and compressed, so it is fast. A capture button switches the camera
# to a higher resolution for one picture and saves it as NAME_DATE_TIME.jpg or .png in
# ~/WS_PiZero/Captures. Click the picture in the browser to open it in full size.
# Run: python CameraCapture.py      Stop: Ctrl+C
# Then open on the PC:  http://10.42.0.1:8500    (Pi hotspot)
#                  or:  http://10.12.194.1:8500  (USB cable)
import re
import time
from datetime import datetime
from pathlib import Path
from threading import Lock

import cv2
from flask import Flask, Response, jsonify, request, send_from_directory
from picamera2 import Picamera2

STREAM_SIZE = (768, 432)        # 16:9, same view as the captures
STREAM_JPEG_QUALITY = 50        # lower = smaller pictures, but less detail
CAPTURE_JPEG_QUALITY = 95
PORT = 8500
FOLDER = Path.home() / "WS_PiZero" / "Captures"
CAPTURE_SIZES = {               # one button for each size
    "2304 x 1296": (2304, 1296),
    "Full HD 1920 x 1080": (1920, 1080),
    "HD 1280 x 720": (1280, 720),
    "640 x 360": (640, 360),
}

BUTTONS = "\n".join(f'<button onclick="capture(this)">{name}</button>' for name in CAPTURE_SIZES)
PAGE = """<!doctype html>
<title>Pi Zero capture</title>
<body style="font-family: sans-serif; text-align: center">
<h2>Pi Zero capture</h2>
<img src="/stream" style="max-width: 100%">
<p>Name <input id="name" value="capture">
<select id="format"><option value="jpg">JPG</option><option value="png">PNG (no loss, larger)</option></select></p>
<p>BUTTONS</p>
<p id="msg"></p>
<a id="link" target="_blank"><img id="last" style="max-width: 100%; width: 768px" hidden></a>
<script>
async function capture(button) {
    const msg = document.getElementById("msg"), last = document.getElementById("last");
    const buttons = document.querySelectorAll("button");
    buttons.forEach(b => b.disabled = true);
    msg.textContent = "Taking the picture...";
    try {
        const reply = await fetch("/capture", {
            method: "POST",
            headers: {"Content-Type": "application/json"},
            body: JSON.stringify({size: button.textContent, name: document.getElementById("name").value,
                                  format: document.getElementById("format").value})});
        const result = await reply.json();
        msg.textContent = result.text;
        if (result.file) {
            last.src = document.getElementById("link").href = "/captures/" + result.file;
            last.hidden = false;
        }
    } catch (error) {
        msg.textContent = "The Pi did not answer: " + error;
    }
    buttons.forEach(b => b.disabled = false);
}
</script>
""".replace("BUTTONS", BUTTONS)

FOLDER.mkdir(parents=True, exist_ok=True)
picam2 = Picamera2()
# picamera2 calls this format RGB888, but the array is in OpenCV's BGR order
picam2.configure(picam2.create_video_configuration(main={"format": "RGB888", "size": STREAM_SIZE}))
camera_lock = Lock()            # the live view and the captures share the camera
app = Flask(__name__)


def draw_text(image, text):
    """Green text with a black outline, readable on any background."""
    for color, thickness in ((0, 0, 0), 4), ((0, 255, 0), 1):
        cv2.putText(image, text, (10, 25), cv2.FONT_HERSHEY_SIMPLEX, 0.6, color, thickness, cv2.LINE_AA)


@app.route("/")
def index():
    return PAGE


@app.route("/stream")
def stream():
    def frames():
        fps = 0.0
        last_time = time.monotonic()
        while True:
            with camera_lock:
                image = picam2.capture_array()
            now = time.monotonic()
            fps = 0.9 * fps + 0.1 / (now - last_time)       # smoothed, so the number is easy to read
            last_time = now
            draw_text(image, f"Res: {STREAM_SIZE[0]}x{STREAM_SIZE[1]} | FPS: {fps:.1f}")
            ok, jpeg = cv2.imencode(".jpg", image, [cv2.IMWRITE_JPEG_QUALITY, STREAM_JPEG_QUALITY])
            if ok:
                yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + jpeg.tobytes() + b"\r\n"

    return Response(frames(), mimetype="multipart/x-mixed-replace; boundary=frame")


@app.route("/capture", methods=["POST"])
def capture():
    settings = request.get_json()
    size = CAPTURE_SIZES.get(settings.get("size"))
    file_format = settings.get("format")
    if size is None or file_format not in ("jpg", "png"):
        return jsonify(text="Unknown size or format."), 400

    # Only letters, digits, - and _ in the file name; date and time so nothing is overwritten
    name = re.sub(r"[^A-Za-z0-9_-]+", "_", settings.get("name", "").strip()) or "capture"
    file = f"{name}_{datetime.now():%Y%m%d_%H%M%S_%f}.{file_format}"

    start = time.monotonic()
    still = picam2.create_still_configuration(main={"format": "RGB888", "size": size})
    with camera_lock:
        image = picam2.switch_mode_and_capture_array(still)     # returns to the live view afterwards
    options = [cv2.IMWRITE_JPEG_QUALITY, CAPTURE_JPEG_QUALITY] if file_format == "jpg" else []
    if not cv2.imwrite(str(FOLDER / file), image, options):
        return jsonify(text=f"Could not save {FOLDER / file}"), 500

    file_size = (FOLDER / file).stat().st_size
    return jsonify(file=file, text=f"Saved {FOLDER / file}: {size[0]} x {size[1]}, {file_size / 1e6:.1f} MB "
                                   f"({image.nbytes / file_size:.0f}:1), {time.monotonic() - start:.1f} s")


@app.route("/captures/<file>")
def captures(file):
    return send_from_directory(FOLDER, file)


picam2.start()
if "AfMode" in picam2.camera_controls:      # cameras with autofocus, such as Camera Module 3
    picam2.set_controls({"AfMode": 2})       # 2 = focus continuously
try:
    app.run(host="0.0.0.0", port=PORT, threaded=True)
finally:
    picam2.stop()
