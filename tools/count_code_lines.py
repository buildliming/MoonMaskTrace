"""Count nonblank, noncomment MoonBit source lines by project package."""

from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
CORE_PACKAGES = ("trace", "mask", "raster", "geometry", "maskpng", "coco", "svgmask")


def count_package(package):
    production = tests = 0
    for source in (ROOT / package).glob("*.mbt"):
        count = sum(
            bool(line.strip()) and not line.lstrip().startswith("//")
            for line in source.read_text(encoding="utf-8").splitlines()
        )
        if source.name.endswith(("_test.mbt", "_wbtest.mbt")):
            tests += count
        else:
            production += count
    return production, tests


def main():
    core = tests = 0
    print(f"{'Package':<12} {'Source':>7} {'Tests':>7}")
    for package in CORE_PACKAGES:
        source, test_lines = count_package(package)
        print(f"{package:<12} {source:>7} {test_lines:>7}")
        core += source
        tests += test_lines
    cli, cli_tests = count_package("cmd/main")
    print(f"{'CLI':<12} {cli:>7} {cli_tests:>7}")
    print(f"Core: {core}\nCLI: {cli}\nCore + CLI: {core + cli}\nTests: {tests + cli_tests}")


if __name__ == "__main__":
    main()
