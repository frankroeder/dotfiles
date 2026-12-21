"""asahi-bar-ink: light ink, dark ink, or mist. No wallpaper, no ImageMagick."""

import subprocess
import sys
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path

sys.dont_write_bytecode = True
SRC = Path(__file__).resolve().parent / "asahi-bar-ink"
loader = SourceFileLoader("asahi_bar_ink", str(SRC))
ink = module_from_spec(spec_from_loader("asahi_bar_ink", loader))
sys.modules["asahi_bar_ink"] = ink
loader.exec_module(ink)

FG, BG = "#cdd6f4", "#11111b"
FAILED = 0


def fail(msg):
  global FAILED
  FAILED += 1
  print("FAIL  " + msg, file=sys.stderr)


def ok(cond, msg):
  print("ok   " + msg) if cond else fail(msg)


def main():
  black = ink.decide(FG, BG, [(0, 0, 0)] * 20, 5, 4, "")
  white = ink.decide(FG, BG, [(1, 1, 1)] * 20, 5, 4, "")
  ok(black == FG, "black strip → light ink (" + black + ")")
  ok(white == BG, "white strip → dark ink (" + white + ")")
  half = [(0, 0, 0)] * 10 + [(1, 1, 1)] * 10
  ok(ink.decide(FG, BG, half, 5, 4, "") == "mist", "a strip split black and white mists")

  w, h = 40, 5
  pixels = [(0, 0, 0)] * (w * h)
  pixels[2 * w + 2] = (1, 1, 1)
  ok(ink.decide(FG, BG, pixels, w, h, "") == FG, "one star does not mist a strip with no widget spans")
  ok(ink.decide(FG, BG, pixels, w, h, "0.00-1.00") == "mist", "a star under a widget span mists")
  ok(ink.decide(FG, BG, pixels, w, h, "0.80-0.90") == FG, "a star between the widgets does not mist")

  out = subprocess.run(
    [str(SRC), "top", "40", FG, BG, "--background", "/no/such-wallpaper", "--screen", "100x80"],
    capture_output=True, text=True, check=False,
  )
  ok(out.returncode == 0 and out.stdout.strip() == "mist", "a missing wallpaper falls back to the mist")
  bad = subprocess.run([str(SRC), "left", "40", FG, BG], capture_output=True, text=True, check=False)
  ok(bad.returncode == 0 and bad.stdout.strip() == "mist", "only the top edge is sampled; anything else falls back")

  # The PPM magick writes with -compress none.
  ok(ink.parse_ppm(b"P3\n# c\n2 1\n255\n0 0 0 255 255 255\n") == ([(0, 0, 0), (1, 1, 1)], 2, 1), "plain PPM parsed")
  ok(ink.parse_ppm(b"P3\n2 1\n255\n0 0 0") is None and ink.parse_ppm(b"") is None, "short or empty output → no sample")

  if FAILED:
    print(str(FAILED) + " failed", file=sys.stderr)
    return 1
  print("all passed")
  return 0


if __name__ == "__main__":
  sys.exit(main())
