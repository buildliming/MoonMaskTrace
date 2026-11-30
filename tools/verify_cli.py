"""Verify SVG and PNG results with Qt and Pillow rather than the core library."""

import json
from pathlib import Path
import subprocess
from xml.etree import ElementTree

from PIL import Image
from PySide6.QtCore import QByteArray
from PySide6.QtGui import QImage, QPainter
from PySide6.QtSvg import QSvgRenderer


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "out" / "verification"
CLI = ["moon", "run", "--target", "js", "cmd/main", "--"]


def run_cli(*args, expected_code=0, error_message=None):
    result = subprocess.run(
        [*CLI, *map(str, args)],
        cwd=ROOT, capture_output=True, text=True, encoding="utf-8", timeout=30,
    )
    if result.returncode != expected_code:
        raise RuntimeError(f"{args}: exit {result.returncode}\n{result.stderr}")
    if expected_code != 0 and not result.stderr.strip():
        raise RuntimeError(f"{args}: expected an error message")
    if error_message is not None and error_message not in result.stderr:
        raise RuntimeError(f"{args}: unexpected error message\n{result.stderr}")
    return result.stdout


def verify_svg(name, source, size, expected, *args):
    target = OUTPUT / f"{name}.svg"
    run_cli(source, target, *args)
    verify_rendered_svg(target, size, expected)


def verify_rendered_svg(target, size, expected):
    name = target.stem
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


def verify_restored_png(target, size, expected):
    with Image.open(target) as image:
        if image.size != size or image.convert("L").tobytes() != expected:
            raise RuntimeError(f"{target.name}: decoded PNG differs from the expected mask")


def verify_binary_workflow():
    source = ROOT / "examples" / "rings.png"
    document = OUTPUT / "rings.json"
    target = OUTPUT / "rings-restored.png"
    run_cli("export", source, document, "--verify")
    run_cli("rasterize", document, target)
    with Image.open(source) as image:
        verify_restored_png(target, image.size, image.convert("L").tobytes())
    report = json.loads(run_cli("compare", source, target))
    if (report["different_pixels"], report["iou"], report["dice"]) != (0, 1, 1):
        raise RuntimeError(f"Unexpected binary comparison: {report}")
    stats = json.loads(run_cli("inspect", source, "--components"))
    areas = [region["area"] for region in stats["regions"]]
    if (stats["holes"], stats["components"], len(areas), sum(areas)) != (
        1, 6, 6, stats["foreground_pixels"],
    ):
        raise RuntimeError(f"Unexpected fixture topology: {stats}")

    damaged = OUTPUT / "invalid-geometry.json"
    geometry = json.loads(document.read_text(encoding="utf-8"))
    geometry["width"] = 20_000_000
    geometry["height"] = 1
    damaged.write_text(json.dumps(geometry), encoding="utf-8")
    before = target.read_bytes()
    run_cli("rasterize", damaged, target, expected_code=1)
    if before != target.read_bytes():
        raise RuntimeError("Invalid geometry replaced an existing output")
    print("PASS binary export, restore, inspect and compare")


def verify_label_workflow():
    size = (9, 6)
    label_rows = [
        [17, 17, 17, 17, 17, 17, 17, 17, 17],
        [17,  7,  7,  7,  7,  7,  0,  0, 17],
        [17,  7, 17, 17, 17,  7,  0,  0, 17],
        [17,  7, 17, 99, 17,  7,  0,  0, 17],
        [17,  7,  7,  7,  7,  7, 17, 17, 17],
        [17, 17, 17, 17, 17, 17, 17, 17, 17],
    ]
    expected = bytes(label for row in label_rows for label in row)
    source = ROOT / "examples" / "labels.png"
    document = OUTPUT / "labels.json"
    svg = OUTPUT / "labels.svg"
    target = OUTPUT / "labels-restored.png"
    run_cli("labels", source, document, "--format", "json", "--background", "17", "--verify")
    run_cli("labels", source, svg, "--background", "17", "--verify")
    run_cli("rasterize", document, target)
    verify_restored_png(target, size, expected)
    report = json.loads(run_cli("compare-labels", source, target))
    if report["different_pixels"] != 0 or any(category["iou"] != 1 for category in report["categories"]):
        raise RuntimeError(f"Unexpected category comparison: {report}")
    changed = OUTPUT / "labels-changed.png"
    Image.frombytes("L", size, bytes([99]) + expected[1:]).save(changed)
    report = json.loads(run_cli("compare-labels", source, changed))
    if report["different_pixels"] != 1 or [c["label"] for c in report["categories"]] != [0, 7, 17, 99]:
        raise RuntimeError(f"Changed label was not reported: {report}")
    layers = ElementTree.parse(svg).getroot().findall("{http://www.w3.org/2000/svg}path")
    if [node.get("data-label") for node in layers] != ["0", "7", "99"]:
        raise RuntimeError("Label SVG lost a category or changed category order")
    verify_rendered_svg(svg, size, bytes(0 if item == 17 else 255 for item in expected))
    same_path = OUTPUT / "labels-same-path.png"
    same_path.write_bytes(source.read_bytes())
    run_cli("labels", same_path, same_path, expected_code=1)
    verify_restored_png(same_path, size, expected)
    print("PASS label JSON round trip and input-file protection")


def verify_cleanup():
    size = (7, 5)
    rows = ["......#", ".###...", ".#.#...", ".###...", "......."]
    source = OUTPUT / "cleanup.png"
    Image.frombytes("L", size, bytes(0 if p == "#" else 255 for row in rows for p in row)).save(source)
    cleaned_rows = [".......", ".###...", ".###...", ".###...", "......."]
    expected = bytes(255 if p == "#" else 0 for row in cleaned_rows for p in row)
    verify_svg("cleanup", source, size, expected, "--mode", "otsu", "--min-component-area", "2",
               "--max-hole-area", "1", "--verify")


def verify_adaptive_threshold():
    width, height = size = (9, 5)
    radius, bias = 1, 8
    gray = [32 + x * 20 - (28 if y == 2 and x % 2 == 0 else 0)
            for y in range(height) for x in range(width)]
    opacity = [0 if i % 11 == 3 else 255 for i in range(len(gray))]
    source = OUTPUT / "uneven-lighting.png"
    image = Image.new("RGBA", size)
    image.putdata([(v, v, v, a) for v, a in zip(gray, opacity, strict=True)])
    image.save(source)
    expected = bytearray()
    for y in range(height):
        for x in range(width):
            index = y * width + x
            samples = [gray[row * width + column]
                       for row in range(max(0, y - radius), min(height, y + radius + 1))
                       for column in range(max(0, x - radius), min(width, x + radius + 1))
                       if opacity[row * width + column]]
            foreground = opacity[index] and (gray[index] + bias) * len(samples) < sum(samples)
            expected.append(255 if foreground else 0)
    verify_svg("adaptive", source, size, bytes(expected), "--mode", "adaptive",
               "--radius", str(radius), "--bias", str(bias), "--verify")


def verify_transform_workflow():
    source = ROOT / "examples" / "labels.png"
    geometry = OUTPUT / "transform-source.json"
    rotated = OUTPUT / "transform-rotated.json"
    mirrored = OUTPUT / "transform-mirrored.json"
    target = OUTPUT / "transform-restored.png"
    run_cli("labels", source, geometry, "--background", "17", "--format", "json")
    run_cli("transform", geometry, rotated, "rotate90")
    run_cli("transform", rotated, mirrored, "flip-x")
    run_cli("rasterize", mirrored, target)
    with Image.open(source) as image:
        expected = image.transpose(Image.Transpose.ROTATE_270).transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    verify_restored_png(target, expected.size, expected.tobytes())
    run_cli("transform", geometry, mirrored, "rotate45", expected_code=2)
    print("PASS clockwise rotation and mirror against Pillow")


def verify_coco_workflow():
    rows = ["#####.#..", *["#####...."] * 4, *["#####...#"] * 2, "######..#"]
    size = (9, 8)
    expected = bytes(0 if cell == "#" else 255 for row in rows for cell in row)
    source = OUTPUT / "coco-mask.png"
    Image.frombytes("L", size, expected).save(source)

    plain = OUTPUT / "coco-mask.json"
    run_cli("coco-export", source, plain, "--verify")
    if json.loads(plain.read_text(encoding="utf-8")) != {
        "size": [8, 9], "counts": [0, 40, 7, 2, 20, 3],
    }:
        raise RuntimeError("Unexpected COCO column-major runs")

    compressed = OUTPUT / "coco-compressed.json"
    run_cli("coco-export", source, compressed, "--compressed", "--verify")
    reference = {"size": [8, 9], "counts": "0X17jN=1"}
    if json.loads(compressed.read_text(encoding="utf-8")) != reference:
        raise RuntimeError("Unexpected compressed COCO delta string")

    fixture = OUTPUT / "coco-reference.json"
    fixture.write_text(json.dumps(reference), encoding="utf-8")
    for entry in (plain, fixture):
        target = OUTPUT / f"{entry.stem}-restored.png"
        run_cli("coco-import", entry, target)
        verify_restored_png(target, size, expected)
    print("PASS COCO column-major array and compressed RLE interchange")


def verify_svg_import():
    label_source = ROOT / "examples" / "labels.png"
    binary_source = ROOT / "examples" / "rings.png"
    svg = OUTPUT / "import-source.svg"
    target = OUTPUT / "import-restored.png"
    run_cli(binary_source, svg)
    run_cli("svg-import", svg, target)
    with Image.open(binary_source) as image:
        verify_restored_png(target, image.size, image.convert("L").tobytes())

    run_cli("labels", label_source, svg, "--background", "17")
    run_cli("svg-import", svg, target)
    with Image.open(label_source) as image:
        labels = image.convert("L")
    verify_restored_png(target, labels.size, labels.tobytes())

    # The old writer stored the labels but did not put background on the root.
    old_svg = svg.read_text(encoding="utf-8").replace(' data-background="17"', "")
    svg.write_text(old_svg, encoding="utf-8")
    run_cli("svg-import", svg, target, "--background", "17")
    verify_restored_png(target, labels.size, labels.tobytes())

    unsupported = old_svg.replace("<path ", '<path transform="translate(1 0)" ', 1)
    svg.write_text(unsupported, encoding="utf-8")
    before = target.read_bytes()
    run_cli("svg-import", svg, target, "--background", "17", expected_code=1)
    if target.read_bytes() != before:
        raise RuntimeError("Unsupported SVG replaced an existing output")

    empty = OUTPUT / "empty-labels.png"
    Image.new("L", (4, 2), 17).save(empty)
    run_cli("labels", empty, svg, "--background", "17")
    run_cli("svg-import", svg, target)
    verify_restored_png(target, (4, 2), bytes([17] * 8))
    print("PASS binary and categorical SVG imports, including an empty label map")


def verify_crop_workflow():
    json_file = OUTPUT / "crop-source.json"
    target = OUTPUT / "crop-restored.png"
    binary_source = ROOT / "examples" / "rings.png"
    run_cli("export", binary_source, json_file)
    run_cli("crop", json_file, target, 8, 8, 23, 23)
    with Image.open(binary_source) as image:
        expected = image.crop((8, 8, 31, 31)).convert("L")
    verify_restored_png(target, expected.size, expected.tobytes())

    label_source = ROOT / "examples" / "labels.png"
    run_cli("labels", label_source, json_file, "--format", "json", "--background", "17")
    run_cli("crop", json_file, target, 1, 1, 7, 4)
    with Image.open(label_source) as image:
        expected = image.crop((1, 1, 8, 5)).convert("L")
    verify_restored_png(target, expected.size, expected.tobytes())

    # The original document has 25 million pixels, above the full PNG limit.
    document = {
        "version": 1, "kind": "labels", "width": 5000, "height": 5000,
        "background": 17,
        "layers": [{"label": 9, "rings": [{
            "hole": False, "points": [[0, 0], [5000, 0], [5000, 5000], [0, 5000]],
        }]}],
    }
    json_file.write_text(json.dumps(document), encoding="utf-8")
    run_cli("rasterize", json_file, target, expected_code=1)
    run_cli("crop", json_file, target, 4987, 4993, 13, 7)
    verify_restored_png(target, (13, 7), bytes([9] * (13 * 7)))
    run_cli("crop", json_file, target, 4999, 0, 2, 1, expected_code=1)
    print("PASS binary and categorical crops, including a 25-megapixel virtual canvas")


def verify_label_png_layouts():
    size = (2, 1)
    source = OUTPUT / "label-layout.png"
    document = OUTPUT / "label-layout.json"
    for mode, values in (
        ("LA", [(17, 255), (99, 255)]),
        ("RGB", [(17, 17, 17), (99, 99, 99)]),
        ("RGBA", [(17, 17, 17, 255), (99, 99, 99, 255)]),
    ):
        image = Image.new(mode, size)
        image.putdata(values)
        image.save(source)
        run_cli("labels", source, document, "--format", "json", "--background", "17", "--verify")
        result = json.loads(document.read_text(encoding="utf-8"))
        if [layer["label"] for layer in result["layers"]] != [99]:
            raise RuntimeError(f"Unexpected label on {mode} input")
    Image.new("RGB", size, (20, 0, 20)).save(source)
    run_cli("labels", source, document, expected_code=1)
    Image.new("LA", size, (20, 254)).save(source)
    run_cli("labels", source, document, expected_code=1)
    Image.new("RGBA", size, (20, 20, 20, 0)).save(source)
    run_cli("labels", source, document, expected_code=1)
    print("PASS lossless grayscale label read in PNG channel layouts")


def verify_label_png_precision():
    size = (3, 1)
    source = OUTPUT / "labels-16-bit.png"
    Image.frombytes("I;16", size, b"\x01\x00\x02\x00\xff\xff").save(source)
    reference = OUTPUT / "labels-8-bit.png"
    Image.frombytes("L", size, bytes([1, 2, 255])).save(reference)
    document = OUTPUT / "labels-precision.json"
    run_cli("labels", reference, document, "--format", "json", "--verify")
    before = document.read_bytes()
    error = "16-bit PNG samples are unsupported for label masks"
    run_cli("labels", source, document, "--format", "json", "--verify",
            expected_code=1, error_message=error)
    if document.read_bytes() != before:
        raise RuntimeError("Unsupported label precision replaced an existing output")
    run_cli("compare-labels", reference, source, expected_code=1, error_message=error)
    verify_svg("luma-16-bit", source, size, bytes([255, 255, 0]))


def verify_photo():
    examples = ROOT / "examples"
    mask = examples / "blue-marble-mask.png"
    svg = examples / "blue-marble.svg"
    with Image.open(mask) as image:
        size = image.size
        expected = image.convert("L").tobytes()
    verify_svg(
        "blue-marble", examples / "blue-marble.png", size,
        bytes(255 - value for value in expected),
        "--threshold", "10", "--invert", "--min-component-area", "64",
        "--max-hole-area", "64", "--verify",
    )
    restored = OUTPUT / "blue-marble-restored.png"
    run_cli("svg-import", svg, restored)
    verify_restored_png(restored, size, expected)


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
    verify_binary_workflow()
    verify_label_workflow()
    verify_cleanup()
    verify_adaptive_threshold()
    verify_transform_workflow()
    verify_coco_workflow()
    verify_svg_import()
    verify_crop_workflow()
    verify_label_png_layouts()
    verify_label_png_precision()
    verify_photo()


if __name__ == "__main__":
    main()
