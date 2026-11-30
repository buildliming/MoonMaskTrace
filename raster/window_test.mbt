///|
fn[T] crop_pixels(
  pixels : Array[T],
  stride : Int32,
  window : @raster.Window,
) -> Array[T] {
  Array::makei(window.width * window.height, i => {
    let x = window.x + i % window.width
    let y = window.y + i / window.width
    pixels[y * stride + x]
  })
}

///|
test "every crop of every 3x3 binary mask matches the source pixels" {
  for pattern in 0..<512 {
    let pixels = Array::makei(9, i => (pattern & (1 << i)) != 0)
    let rings = @trace.trace({ width: 3, height: 3, pixels, })
    for y in 0..<3 {
      for x in 0..<3 {
        for bottom in (y + 1)..<=3 {
          for right in (x + 1)..<=3 {
            let window : @raster.Window = {
              x,
              y,
              width: right - x,
              height: bottom - y,
            }
            let cropped = @raster.rasterize_window(3, 3, rings, window)
            assert_eq(cropped.width, window.width)
            assert_eq(cropped.height, window.height)
            assert_eq(cropped.pixels, crop_pixels(pixels, 3, window))
          }
        }
      }
    }
  }
}

///|
test "every crop of every 3x2 three-label mask matches the source pixels" {
  for pattern in 0..<729 {
    let mut remaining = pattern
    let pixels = Array::make(6, 0)
    for i in 0..<pixels.length() {
      pixels[i] = remaining % 3
      remaining /= 3
    }
    let layers = @trace.trace_labels(3, 2, pixels, background=1)
    for y in 0..<2 {
      for x in 0..<3 {
        for bottom in (y + 1)..<=2 {
          for right in (x + 1)..<=3 {
            let window : @raster.Window = {
              x,
              y,
              width: right - x,
              height: bottom - y,
            }
            assert_eq(
              @raster.rasterize_labels_window(
                3,
                2,
                layers,
                window,
                background=1,
              ),
              crop_pixels(pixels, 3, window),
            )
          }
        }
      }
    }
  }
}

///|
test "a small window on a large canvas keeps parity across holes and islands" {
  let side = 46000
  let window : @raster.Window = { x: 45995, y: 45996, width: 5, height: 4, }
  let outer = rectangle(0, 0, side, side)
  let hole = rectangle(45996, 45996, 45999, 45999)
  let island = rectangle(45997, 45997, 45998, 45998)
  let rings = [outer, hole, island]
  let crop = @raster.rasterize_window(side, side, rings, window)
  let expected = [
    true, false, false, false, true, true, false, true, false, true, true, false,
    false, false, true, true, true, true, true, true,
  ]
  assert_eq(crop.pixels, expected)
  let layers : Array[@trace.LabelRings] = [
    { label: -7, rings, },
    { label: 19, rings: [rectangle(45996, 45996, 45997, 45997)], },
  ]
  let labels = @raster.rasterize_labels_window(side, side, layers, window)
  let expected_labels = expected.map(value => if value { -7 } else { 0 })
  expected_labels[1] = 19
  assert_eq(labels, expected_labels)
}

///|
test "window overlap is local and reports original canvas coordinates" {
  let rings = [rectangle(5, 6, 8, 9)]
  let layers : Array[@trace.LabelRings] = [
    { label: 1, rings, },
    { label: 2, rings, },
  ]
  let outside : @raster.Window = { x: 15, y: 17, width: 1, height: 1, }
  let inside : @raster.Window = { x: 6, y: 7, width: 1, height: 1, }
  assert_eq(@raster.rasterize_labels_window(20, 20, layers, outside), [0])
  let overlap = raised_error(() => {
    @raster.rasterize_labels_window(20, 20, layers, inside)
  })
  assert_true(overlap is OverlappingLabels(1, 2, 6, 7))
}

///|
test "windows reject overflow and still validate geometry outside the crop" {
  let bad_windows : Array[@raster.Window] = [
    { x: -1, y: 0, width: 1, height: 1, },
    { x: 0, y: 0, width: 0, height: 1, },
    { x: 2147483647, y: 0, width: 2147483647, height: 1, },
    { x: 0, y: 2147483647, width: 1, height: 2147483647, },
  ]
  for window in bad_windows {
    let error = raised_error(() => @raster.rasterize_window(5, 5, [], window))
    assert_true(error is InvalidWindow(_, _, _, _))
  }
  let window : @raster.Window = { x: 0, y: 0, width: 1, height: 1, }
  let invalid_canvas = raised_error(() => {
    @raster.rasterize_window(65536, 65536, [], window)
  })
  assert_true(invalid_canvas is InvalidDimensions(65536, 65536))
  let rings = [rectangle(4, 4, 6, 5)]
  let invalid_rings = raised_error(() => {
    @raster.rasterize_window(5, 5, rings, window)
  })
  assert_true(invalid_rings is InvalidRing(0, _))
  let layers : Array[@trace.LabelRings] = [{ label: 1, rings, }]
  let invalid_layers = raised_error(() => {
    @raster.rasterize_labels_window(5, 5, layers, window)
  })
  assert_true(invalid_layers is InvalidRing(0, _))
}
