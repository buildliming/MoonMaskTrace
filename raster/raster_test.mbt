///|
fn rectangle(
  left : Int32,
  top : Int32,
  right : Int32,
  bottom : Int32,
) -> @trace.Ring {
  {
    points: [
      { x: left, y: top, },
      { x: right, y: top, },
      { x: right, y: bottom, },
      { x: left, y: bottom, },
    ],
    is_hole: false,
  }
}

///|
fn[T] raised_error(
  run : () -> T raise @raster.RasterError,
) -> @raster.RasterError raise {
  try run() catch {
    error => error
  } noraise {
    _ => fail("expected a rasterization error")
  }
}

///|
test "rasterization reconstructs all 3x3 masks" {
  for pattern in 0..<512 {
    let expected : @trace.Mask = {
      width: 3,
      height: 3,
      pixels: Array::makei(9, fn(i) { (pattern & (1 << i)) != 0 }),
    }
    let rings = @trace.trace(expected)
    let actual = @raster.rasterize(3, 3, rings)
    assert_eq(actual.pixels, expected.pixels)
  }
}

///|
test "the even-odd rule fills nested rings regardless of flags or winding" {
  let hole = rectangle(1, 1, 4, 4)
  let rings = [
    rectangle(0, 0, 5, 5),
    hole,
    { points: rectangle(2, 2, 3, 3).points.rev(), is_hole: true, },
  ]
  let result = @raster.rasterize(5, 5, rings)
  for i, value in result.pixels {
    let x = i % 5
    let y = i / 5
    assert_eq(value, x == 0 || x == 4 || y == 0 || y == 4 || (x == 2 && y == 2))
  }
}

///|
test "coincident rings cancel and empty rings fill nothing" {
  let full = rectangle(0, 0, 2, 2)
  let doubled = @raster.rasterize(2, 2, [full, full])
  let empty = @raster.rasterize(2, 2, [])
  assert_eq(doubled.pixels, [false, false, false, false])
  assert_eq(empty.pixels, doubled.pixels)
}

///|
test "invalid raster dimensions and malformed ring vertices give typed errors" {
  let invalid_dimensions = raised_error(() => {
    @raster.rasterize(65536, 65536, [])
  })
  assert_true(invalid_dimensions is InvalidDimensions(65536, 65536))
  let ring = rectangle(0, 0, 2, 2)
  let outside = raised_error(() => @raster.rasterize(1, 1, [ring]))
  assert_true(outside is InvalidRing(0, _))
  ring.points[1] = { x: 1, y: 1, }
  let diagonal = raised_error(() => @raster.rasterize(2, 2, [ring]))
  assert_true(diagonal is InvalidRing(0, _))
  let degenerate : @trace.Ring = {
    points: [{ x: 0, y: 0, }, { x: 1, y: 0, }, { x: 0, y: 0, }, { x: 0, y: 1, }],
    is_hole: false,
  }
  let zero_area = raised_error(() => @raster.rasterize(2, 2, [degenerate]))
  assert_true(zero_area is InvalidRing(0, _))
}

///|
test "comparison reports all confusion counts and overlap scores" {
  let expected : @trace.Mask = {
    width: 5,
    height: 1,
    pixels: [true, true, true, false, false],
  }
  let actual : @trace.Mask = {
    ..expected,
    pixels: [true, true, false, true, false],
  }
  let result = @raster.compare(expected, actual)
  assert_eq(result.true_positive, 2)
  assert_eq(result.true_negative, 1)
  assert_eq(result.false_positive, 1)
  assert_eq(result.false_negative, 1)
  assert_eq(result.different_pixels(), 2)
  assert_eq(result.iou(), 0.5)
  assert_eq(result.dice(), 2.0 / 3.0)
  let blank = @raster.rasterize(5, 1, [])
  let both_blank = @raster.compare(blank, blank)
  assert_eq(both_blank.iou(), 1.0)
  assert_eq(both_blank.dice(), 1.0)
  let one_blank = @raster.compare(expected, blank)
  assert_eq(one_blank.iou(), 0.0)
  assert_eq(one_blank.dice(), 0.0)
}

///|
test "comparison validates each mask and refuses dimension mismatches" {
  let valid : @trace.Mask = { width: 2, height: 1, pixels: [true, false], }
  let invalid : @trace.Mask = { ..valid, pixels: [true], }
  let transposed : @trace.Mask = { ..valid, width: 1, height: 2, }
  let bad_pixels = raised_error(() => @raster.compare(valid, invalid))
  assert_true(bad_pixels is InvalidPixelCount(2, 1))
  let mismatched = raised_error(() => @raster.compare(valid, transposed))
  assert_true(mismatched is DimensionMismatch(2, 1, 1, 2))
}

///|
test "label rasterization restores independent layer regions and holes" {
  let pixels = [
    9, 9, 9, 9, 9, 9, 9, 3, 3, 3, 3, 9, 9, 3, 4, 9, 3, 9, 9, 3, 9, 4, 3, 9, 9, 3,
    3, 3, 3, 9, 9, 9, 9, 9, 9, 8,
  ]
  let layers = @trace.trace_labels(6, 6, pixels, background=9)
  assert_eq(@raster.rasterize_labels(6, 6, layers, background=9), pixels)
  assert_eq(@raster.rasterize_labels(2, 1, [], background=9), [9, 9])
}

///|
test "sparse label scan agrees with every three-value 3x2 mask" {
  for pattern in 0..<729 {
    let mut remaining = pattern
    let pixels = Array::make(6, 0)
    for i in 0..<pixels.length() {
      pixels[i] = remaining % 3
      remaining /= 3
    }
    let layers = @trace.trace_labels(3, 2, pixels)
    assert_eq(@raster.rasterize_labels(3, 2, layers), pixels)
  }
}

///|
test "many sparse labels may each span almost the full canvas" {
  let width = 653
  let height = 311
  let pixels = Array::make(width * height, 0)
  let layers : Array[@trace.LabelRings] = []
  for label in 1..<=96 {
    let x = width - 1 - label
    pixels[label] = label
    pixels[(height - 1) * width + x] = label
    layers.push({
      label,
      rings: [
        rectangle(x, height - 1, x + 1, height),
        rectangle(label, 0, label + 1, 1),
      ],
    })
  }
  let full = rectangle(0, 0, width, height)
  layers.push({ label: 97, rings: [full, full], })
  assert_eq(@raster.rasterize_labels(width, height, layers), pixels)
}

///|
test "duplicate, background and overlapping labels give typed errors" {
  let first : @trace.LabelRings = { label: 1, rings: [rectangle(1, 1, 2, 2)], }
  let second : @trace.LabelRings = { ..first, label: 2, }
  let duplicate = raised_error(() => {
    @raster.rasterize_labels(2, 2, [first, first])
  })
  assert_true(duplicate is DuplicateLabel(1))
  let background = raised_error(() => {
    @raster.rasterize_labels(2, 2, [first], background=1)
  })
  assert_true(background is BackgroundLabel(1))
  let overlap = raised_error(() => {
    @raster.rasterize_labels(2, 2, [first, second])
  })
  assert_true(overlap is OverlappingLabels(1, 2, 1, 1))
}

///|
test "overlap diagnostics preserve the first row-major collision" {
  let first : @trace.LabelRings = {
    label: 1,
    rings: [rectangle(0, 1, 1, 2), rectangle(2, 0, 3, 1)],
  }
  let second : @trace.LabelRings = {
    label: 2,
    rings: [rectangle(0, 0, 1, 2), rectangle(2, 0, 3, 2)],
  }
  let overlap = raised_error(() => {
    @raster.rasterize_labels(3, 2, [first, second])
  })
  assert_true(overlap is OverlappingLabels(1, 2, 2, 0))
}

///|
test "label comparison counts the sorted union of categories" {
  let expected = [0, 2, 2, -9, 7, 0, -9, 0]
  let actual = [0, 2, -9, -9, 2, 0, 0, 2147483647]
  let result = @raster.compare_labels(4, 2, expected, actual)
  assert_eq(result.matching_pixels, 4)
  assert_eq(result.different_pixels, 4)
  assert_eq(
    result.categories.map(item => {
      (
        item.label,
        item.expected_pixels,
        item.actual_pixels,
        item.intersection_pixels,
      )
    }),
    [
      (-9, 2, 2, 1),
      (0, 3, 3, 2),
      (2, 2, 2, 1),
      (7, 1, 0, 0),
      (2147483647, 0, 1, 0),
    ],
  )
  assert_eq(result.categories[0].iou(), 1.0 / 3.0)
  assert_eq(result.categories[0].dice(), 0.5)
  assert_eq(result.categories[1].iou(), 0.5)
  assert_eq(result.categories[1].dice(), 2.0 / 3.0)
  assert_eq(result.categories[3].iou(), 0.0)
  assert_eq(result.categories[4].dice(), 0.0)
  let identical = @raster.compare_labels(4, 2, expected, expected)
  assert_eq(identical.different_pixels, 0)
  assert_eq(identical.categories[0].iou(), 1.0)
  assert_eq(identical.categories[0].dice(), 1.0)
}

///|
test "label comparison checks dimensions and both pixel buffers" {
  let bad_dims = raised_error(() => @raster.compare_labels(0, 1, [], []))
  assert_true(bad_dims is InvalidDimensions(0, 1))
  let expected_short = raised_error(() => {
    @raster.compare_labels(2, 1, [0], [0, 0])
  })
  assert_true(expected_short is InvalidPixelCount(2, 1))
  let actual_long = raised_error(() => @raster.compare_labels(1, 1, [0], [0, 0]))
  assert_true(actual_long is InvalidPixelCount(1, 2))
}
