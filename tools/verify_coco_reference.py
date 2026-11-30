"""Compare the CLI with pycocotools on deterministic binary masks."""

from importlib.metadata import version
from itertools import groupby
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from PIL import Image
from pycocotools import mask as reference


ROOT = Path(__file__).resolve().parents[1]
CLI = ROOT / "_build/js/debug/build/cmd/main/main.js"


def masks():
    rows = ["#####.#..", *["#####...."] * 4, *["#####...#"] * 2, "######..#"]
    yield np.array([[cell == "#" for cell in row] for row in rows], dtype=np.uint8)
    yield np.zeros((4, 11), dtype=np.uint8)
    yield np.ones((8, 33), dtype=np.uint8)
    yield np.eye(65, 43, dtype=np.uint8)
    yield np.indices((16, 130)).sum(0).astype(np.uint8) % 2
    rng = np.random.default_rng(1147)
    for shape in [(1, 31), (33, 1), (17, 53), (72, 31), (143, 70), (8, 101), (256, 26), (41, 42)]:
        for threshold in [0.01, 0.1, 0.5, 0.9, 0.99]:
            yield (rng.random(shape) < threshold).astype(np.uint8)


def run(*args):
    subprocess.run(["node", str(CLI), *map(str, args)], cwd=ROOT, check=True)


def write_png(mask, path):
    Image.fromarray((1 - mask) * 255).save(path)


def verify(index, mask, folder):
    source = folder / "source.png"
    raster = folder / "raster.png"
    document = folder / "mask.json"
    expected = reference.encode(np.asfortranarray(mask))
    document.write_text(json.dumps({
        "size": expected["size"], "counts": expected["counts"].decode("ascii"),
    }), encoding="utf-8")
    run("coco-import", document, raster)
    with Image.open(raster) as image:
        if not np.array_equal(np.asarray(image.convert("L")) == 0, mask):
            raise RuntimeError(f"Mask {index}: official RLE produced different PNG pixels")

    write_png(mask, source)
    run("coco-export", source, document, "--compressed", "--verify")
    compressed = json.loads(document.read_text(encoding="utf-8"))
    compressed["counts"] = compressed["counts"].encode("ascii")
    if compressed != expected or not np.array_equal(reference.decode(compressed), mask):
        raise RuntimeError(f"Mask {index}: compressed RLE differs from pycocotools")

    run("coco-export", source, document, "--verify")
    plain = json.loads(document.read_text(encoding="utf-8"))
    flat = mask.ravel(order="F")
    counts = [sum(1 for _ in segment) for _, segment in groupby(flat)]
    if flat[0]:
        counts.insert(0, 0)
    official = reference.frPyObjects(plain, *mask.shape)
    if plain != {"size": list(mask.shape), "counts": counts} or not np.array_equal(
        reference.decode(official), mask,
    ):
        raise RuntimeError(f"Mask {index}: uncompressed RLE differs from column-major reference")


def main():
    subprocess.run(["moon", "build", "--target", "js", "--deny-warn", "cmd/main"], cwd=ROOT, check=True)
    fixtures = list(masks())
    with TemporaryDirectory(prefix="moonmasktrace-coco-") as folder:
        for index, mask in enumerate(fixtures, 1):
            verify(index, mask, Path(folder))
    print(f"PASS pycocotools {version('pycocotools')}: {len(fixtures)} masks, compressed bytes and decoded pixels")


if __name__ == "__main__":
    main()
