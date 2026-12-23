# Process camera pictures with OpenCV and show the result in a web browser.
# Run: python ImageProcessing.py MODE      Stop: Ctrl+C
# MODE: none, gray, threshold, edges, blue
# Then open on the PC:  http://10.42.0.1:8500    (Pi hotspot)
#                  or:  http://10.12.194.1:8500  (USB cable)
import sys
from threading import Lock

import cv2
from flask import Flask, Response
from picamera2 import Picamera2

SIZE = (640, 360)
PORT = 8500
MODES = ("none", "gray", "threshold", "edges", "blue")


def process(image, mode):
    """Change this function to try your own processing. image is in BGR colour order."""
    if mode == "none":
        return image
    if mode == "blue":
        hsv = cv2.cvtColor(image, cv2.COLOR_BGR2HSV)
        mask = cv2.inRange(hsv, (100, 150, 50), (140, 255, 255))
        return cv2.bitwise_and(image, image, mask=mask)
    gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    if mode == "threshold":
        return cv2.threshold(gray, 127, 255, cv2.THRESH_BINARY)[1]
    if mode == "edges":
        return cv2.Canny(gray, 80, 160)
    return gray


mode = sys.argv[1] if len(sys.argv) > 1 else "edges"
if mode not in MODES:
    sys.exit(f"Unknown mode: {mode}. Choose one of: {', '.join(MODES)}")

picam2 = Picamera2()
# picamera2 calls this format RGB888, but the array is in OpenCV's BGR order
picam2.configure(picam2.create_video_configuration(main={"format": "RGB888", "size": SIZE}))
camera_lock = Lock()
app = Flask(__name__)


@app.route("/")
def stream():
    def frames():
        while True:
            with camera_lock:
                image = picam2.capture_array()
            ok, jpeg = cv2.imencode(".jpg", process(image, mode))
            if ok:
                yield b"--frame\r\nContent-Type: image/jpeg\r\n\r\n" + jpeg.tobytes() + b"\r\n"

    return Response(frames(), mimetype="multipart/x-mixed-replace; boundary=frame")


picam2.start()
if "AfMode" in picam2.camera_controls:      # cameras with autofocus, such as Camera Module 3
    picam2.set_controls({"AfMode": 2})       # 2 = focus continuously
try:
    print(f"Mode: {mode}")
    app.run(host="0.0.0.0", port=PORT, threaded=True)
finally:
    picam2.stop()
