"""Run the PNG CLI and verify its SVG output with an independent renderer."""

from pathlib import Path
import subprocess

from PIL import Image
from PySide6.QtCore import QByteArray
from PySide6.QtGui import QImage, QPainter
from PySide6.QtSvg import QSvgRenderer


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "out" / "verification"
CLI = ["moon", "run", "--target", "js", "cmd/main", "--"]


def run_cli(source, target, *args, expected_code=0):
    result = subprocess.run(
        [*CLI, str(source), str(target), *args],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=30,
    )
    if result.returncode != expected_code:
        raise RuntimeError(f"{source.name}: exit {result.returncode}\n{result.stderr}")
    if expected_code != 0 and not result.stderr.strip():
        raise RuntimeError(f"{source.name}: expected an error message")


def verify_svg(name, source, size, expected, *args):
    target = OUTPUT / f"{name}.svg"
    run_cli(source, target, *args)
    renderer = QSvgRenderer(QByteArray(target.read_bytes()))
    width, height = size
    if not renderer.isValid() or renderer.defaultSize().toTuple() != size:
        raise RuntimeError(f"{name}: invalid SVG or unexpected dimensions")
    rendered = QImage(width, height, QImage.Format.Format_RGBA8888)
    rendered.fill(0)
    with QPainter(rendered) as painter:
        renderer.render(painter)
    actual = bytes(rendered.constBits())[3::4]
    if actual != expected:
        for i, (a, b) in enumerate(zip(actual, expected, strict=True)):
            if a != b:
                raise RuntimeError(f"{name}: alpha at ({i % width}, {i // width}) is {a}, expected {b}")
    print(f"PASS {name}: {width * height} pixels")


def main():
    OUTPUT.mkdir(parents=True, exist_ok=True)
    for name in ("rings", "horse", "moonvision-input", "moonvision-letterbox"):
        png = ROOT / "examples" / f"{name}.png"
        with Image.open(png) as source:
            expected = source.convert("L").point([255] * 128 + [0] * 128)
        verify_svg(name, png, expected.size, expected.tobytes())

    rgba = Image.new("RGBA", (6, 1))
    rgba.putdata([
        (0, 0, 0, 0), (0, 0, 0, 127), (127, 127, 127, 128),
        (128, 128, 128, 128), (0, 255, 0, 255), (255, 0, 0, 255),
    ])
    input_path = OUTPUT / "透明图标.png"
    rgba.save(input_path)
    verify_svg("luma", input_path, rgba.size, bytes([0, 255, 255, 0, 0, 255]))
    verify_svg("alpha", input_path, rgba.size, bytes([0, 0, 255, 255, 255, 255]), "--mode", "alpha")

    bad_png = OUTPUT / "invalid.png"
    bad_png.write_bytes(b"not a PNG")
    invalid_output = OUTPUT / "invalid.svg"
    run_cli(bad_png, invalid_output, expected_code=1)
    run_cli(input_path, invalid_output, "--threshold", "256", expected_code=2)
    print("PASS CLI error exits")


if __name__ == "__main__":
    main()
