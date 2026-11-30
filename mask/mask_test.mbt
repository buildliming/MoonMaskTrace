///|
fn mask_from_rows(rows : Array[String]) -> @trace.Mask {
  let pixels = []
  for row in rows {
    for cell in row {
      pixels.push(cell == '#')
    }
  }
  { width: rows[0].length(), height: rows.length(), pixels, }
}

///|
test "RGBA threshold boundaries preserve transparent luma and inclusive alpha rules" {
  let rgba = b"\x00\x00\x00\x00\x7f\x7f\x7f\x7f\x80\x80\x80\x80\x00\xff\x00\xff"
  assert_eq(@mask.from_rgba(4, 1, rgba, Luma(128)).pixels, [
    false, true, false, false,
  ])
  assert_eq(@mask.from_rgba(4, 1, rgba, Luma(150)).pixels, [
    false, true, true, true,
  ])
  assert_eq(@mask.from_rgba(4, 1, rgba, Alpha(128)).pixels, [
    false, false, true, true,
  ])
  assert_eq(@mask.from_rgba(4, 1, rgba, Alpha(0)).pixels, [
    true, true, true, true,
  ])
}

///|
test "Otsu excludes transparent pixels and picks the lowest cut in a tie" {
  let rgba = b"\x00\x00\x00\xff\x7f\x7f\x7f\xff\xfe\xfe\xfe\xff\xfe\xfe\xfe\x00"
  assert_eq(@mask.from_rgba(4, 1, rgba, Otsu).pixels, [
    true, false, false, false,
  ])
}

///|
test "Otsu uses the luma fallback if the visible histogram cannot split" {
  assert_eq(@mask.from_rgba(1, 1, b"\x00\x00\x00\x00", Otsu).pixels, [false])
  assert_eq(@mask.from_rgba(1, 1, b"\x00\x00\x00\xff", Otsu).pixels, [true])
  assert_eq(@mask.from_rgba(1, 1, b"\xff\xff\xff\xff", Otsu).pixels, [false])
}

///|
test "minimum foreground area uses four-connected components and keeps exact cutoff" {
  let source = mask_from_rows(["##..", "..#.", "...#"])
  let result = @mask.clean(source, min_component_area=2)
  let expected = mask_from_rows(["##..", "....", "...."])
  assert_eq(result.pixels, expected.pixels)
  assert_eq(source.pixels, mask_from_rows(["##..", "..#.", "...#"]).pixels)
}

///|
test "small holes fill but diagonal routes to the border remain open" {
  let source = mask_from_rows([".#####", "#.####", "###.##", "####.#", "######"])
  assert_eq(@mask.clean(source, max_hole_area=1).pixels, source.pixels)
  let expected = mask_from_rows([
    ".#####", "#.####", "######", "######", "######",
  ])
  assert_eq(@mask.clean(source, max_hole_area=2).pixels, expected.pixels)
}

///|
test "inversion precedes component filtering and output is independent" {
  let source = mask_from_rows(["###", "#.#", "###"])
  let cleaned = @mask.clean(source, invert=true, min_component_area=2)
  assert_eq(cleaned.pixels, Array::make(9, false))
  let copy = @mask.clean(source)
  copy.pixels[0] = false
  assert_true(source.pixels[0])
}

///|
test "component removal precedes hole area calculation" {
  let source = mask_from_rows(["#####", "#...#", "#.#.#", "#...#", "#####"])
  let cleaned = @mask.clean(source, min_component_area=2, max_hole_area=8)
  let expected = mask_from_rows(["#####", "#...#", "#...#", "#...#", "#####"])
  assert_eq(cleaned.pixels, expected.pixels)
}

///|
test "mask extraction and cleaning reject invalid inputs with typed errors" {
  let bad_size = try {
    ignore(@mask.from_rgba(65536, 65536, b"", Otsu))
    false
  } catch {
    @mask.InvalidDimensions(65536, 65536) => true
    _ => false
  }
  let bad_rgba = try {
    ignore(@mask.from_rgba(1, 1, b"", Otsu))
    false
  } catch {
    @mask.InvalidRgbaLength(4L, 0) => true
    _ => false
  }
  let bad_threshold = try {
    ignore(@mask.from_rgba(1, 1, b"\x00\x00\x00\xff", Alpha(256)))
    false
  } catch {
    @mask.InvalidThreshold(256) => true
    _ => false
  }
  let bad_mask = try {
    ignore(@mask.clean({ width: 1, height: 1, pixels: [], }))
    false
  } catch {
    @mask.InvalidMaskLength(1, 0) => true
    _ => false
  }
  let bad_area = try {
    ignore(@mask.clean(mask_from_rows(["#"]), min_component_area=-1))
    false
  } catch {
    @mask.InvalidAreaLimits(-1, 0) => true
    _ => false
  }
  assert_true(bad_size && bad_rgba && bad_threshold && bad_mask && bad_area)
}
