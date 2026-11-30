///|
test "adjacent labels share a border while diagonal components remain separate" {
  let width = 3
  let height = 3
  let pixels = [9, 0, 5, 9, 0, 5, 9, 5, 0]
  let groups = @trace.trace_labels(width, height, pixels, background=9)
  assert_eq(groups.map(fn(group) { group.label }), [0, 5])
  assert_eq(groups.map(fn(group) { group.rings.length() }), [2, 2])
  for group in groups {
    let mask : @trace.Mask = {
      width,
      height,
      pixels: pixels.map(fn(pixel) { pixel == group.label }),
    }
    assert_raster_matches(mask, group.rings, "label \{group.label}")
  }
}

///|
test "multiple labels have independent holes and a label can fill another label's hole" {
  let width = 7
  let height = 3
  let pixels = [
    2, 2, 2, 0, -3, -3, -3, 2, -3, 2, 0, -3, 0, -3, 2, 2, 2, 0, -3, -3, -3,
  ]
  let groups = @trace.trace_labels(width, height, pixels)
  assert_eq(groups.map(fn(group) { group.label }), [-3, 2])
  assert_eq(groups.map(fn(group) { group.rings.length() }), [3, 2])
  for group in groups {
    assert_eq(group.rings.filter(fn(ring) { ring.is_hole }).length(), 1)
    let mask : @trace.Mask = {
      width,
      height,
      pixels: pixels.map(fn(pixel) { pixel == group.label }),
    }
    assert_grid_rings(mask, group.rings)
    assert_raster_matches(mask, group.rings, "label \{group.label}")
  }
}

///|
test "all three-label 3 by 2 rasters agree with independent binary traces" {
  for pattern in 0..<729 {
    let mut value = pattern
    let pixels = Array::makei(6, fn(_) {
      let label = value % 3
      value = value / 3
      label
    })
    let groups = @trace.trace_labels(3, 2, pixels)
    let mut group_index = 0
    for label in 1..<=2 {
      let mask : @trace.Mask = {
        width: 3,
        height: 2,
        pixels: pixels.map(fn(pixel) { pixel == label }),
      }
      let rings = @trace.trace(mask)
      if !rings.is_empty() {
        let group = groups[group_index]
        assert_eq(group.label, label)
        assert_eq(group.rings.length(), rings.length())
        for i in 0..<rings.length() {
          assert_eq(group.rings[i].points, rings[i].points)
          assert_eq(group.rings[i].is_hole, rings[i].is_hole)
        }
        assert_raster_matches(mask, group.rings, "3x2 label raster \{pattern}")
        group_index += 1
      }
    }
    assert_eq(group_index, groups.length())
  }
}

///|
test "label SVG contains separate even-odd paths with stable label colors" {
  let groups = @trace.trace_labels(3, 1, [2, 0, -1])
  assert_eq(
    @trace.labels_to_svg(3, 1, groups),
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"3\" height=\"1\" viewBox=\"0 0 3 1\">\n" +
    "  <path data-label=\"-1\" fill=\"hsl(223, 70%, 45%)\" fill-rule=\"evenodd\" d=\"M2 0L3 0L3 1L2 1Z\"/>\n" +
    "  <path data-label=\"2\" fill=\"hsl(274, 70%, 45%)\" fill-rule=\"evenodd\" d=\"M0 0L1 0L1 1L0 1Z\"/>\n" +
    "</svg>\n",
  )
  assert_eq(
    @trace.labels_to_svg(3, 1, @trace.trace_labels(3, 1, [0, 0, 0])),
    @trace.to_svg(3, 1, []),
  )
}
