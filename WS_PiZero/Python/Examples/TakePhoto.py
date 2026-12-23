# Take one photo and save it in ~/WS_PiZero/Captures.
# Run: python TakePhoto.py
import time
from datetime import datetime
from pathlib import Path

from picamera2 import Picamera2

SIZE = (1296, 972)      # the OV5647 camera can go up to (2592, 1944)
FOLDER = Path.home() / "WS_PiZero" / "Captures"

FOLDER.mkdir(parents=True, exist_ok=True)
path = FOLDER / f"photo_{datetime.now():%Y%m%d_%H%M%S}.jpg"

picam2 = Picamera2()
picam2.configure(picam2.create_still_configuration(main={"size": SIZE}))
picam2.start()
time.sleep(2)           # let the camera adjust brightness and colour
picam2.capture_file(str(path))
picam2.stop()

print(f"Saved {path}")
