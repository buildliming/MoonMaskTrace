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
fn pixel_center_is_filled(
  rings : Array[@trace.Ring],
  x : Int32,
  y : Int32,
) -> Bool {
  // Double the coordinates to sample the pixel center without rounding.
  let sample_x = x * 2 + 1
  let sample_y = y * 2 + 1
  let mut inside = false
  for ring in rings {
    let n = ring.points.length()
    for i in 0..<n {
      let a = ring.points[i]
      let b = ring.points[(i + 1) % n]
      let (top, bottom) = if a.y < b.y { (a, b) } else { (b, a) }
      if top.y * 2 < sample_y && sample_y < bottom.y * 2 {
        let rise = bottom.y - top.y
        let run = bottom.x - top.x
        if (sample_x - top.x * 2) * rise < (sample_y - top.y * 2) * run {
          inside = !inside
        }
      }
    }
  }
  inside
}

///|
fn assert_grid_rings(
  mask : @trace.Mask,
  rings : Array[@trace.Ring],
) -> Unit raise {
  for ring in rings {
    let n = ring.points.length()
    assert_true(n >= 4)
    let mut twice_area = 0
    for i in 0..<n {
      let a = ring.points[i]
      let b = ring.points[(i + 1) % n]
      assert_true(a.x >= 0 && a.x <= mask.width)
      assert_true(a.y >= 0 && a.y <= mask.height)
      assert_true((a.x == b.x) != (a.y == b.y))
      twice_area += a.x * b.y - b.x * a.y
    }
    assert_true(twice_area != 0)
    assert_eq(twice_area < 0, ring.is_hole)
  }
}

///|
fn assert_raster_matches(
  mask : @trace.Mask,
  rings : Array[@trace.Ring],
  case_label : String,
) -> Unit raise {
  for y in 0..<mask.height {
    for x in 0..<mask.width {
      if pixel_center_is_filled(rings, x, y) != mask.pixels[y * mask.width + x] {
        fail("\{case_label} differs at pixel (\{x}, \{y})")
      }
    }
  }
}

///|
test "contours reconstruct all 512 three by three masks" {
  for pattern in 0..<512 {
    let pixels = Array::make(9, false)
    for i in 0..<9 {
      pixels[i] = (pattern & (1 << i)) != 0
    }
    let mask : @trace.Mask = { width: 3, height: 3, pixels, }
    let rings = @trace.trace(mask)
    assert_grid_rings(mask, rings)
    assert_raster_matches(mask, rings, "3x3 mask \{pattern}")
  }
}

///|
test "an isolated pixel traces the four corners of its own cell" {
  let mask = mask_from_rows(["...", ".#.", "..."])
  let rings = @trace.trace(mask)
  assert_eq(rings.length(), 1)
  assert_eq(rings[0].points.length(), 4)
  assert_false(rings[0].is_hole)
  assert_grid_rings(mask, rings)
  assert_raster_matches(mask, rings, "isolated pixel")
}

///|
test "diagonally touching foreground pixels have separate outer rings" {
  for mask in [mask_from_rows(["#.", ".#"]), mask_from_rows([".#", "#."])] {
    let rings = @trace.trace(mask)
    assert_eq(rings.length(), 2)
    for ring in rings {
      assert_false(ring.is_hole)
      assert_eq(ring.points.length(), 4)
    }
    assert_grid_rings(mask, rings)
    assert_raster_matches(mask, rings, "diagonal touch")
  }
}

///|
test "a background cell with a diagonal opening is not a hole" {
  let mask = mask_from_rows([".##", "#.#", "###"])
  let rings = @trace.trace(mask)
  assert_eq(rings.length(), 1)
  assert_false(rings[0].is_hole)
  assert_grid_rings(mask, rings)
  assert_raster_matches(mask, rings, "diagonal opening to the exterior")
}

///|
test "a hole can contain its own foreground island" {
  let mask = mask_from_rows(["#####", "#...#", "#.#.#", "#...#", "#####"])
  let rings = @trace.trace(mask)
  assert_eq(rings.length(), 3)
  assert_eq(rings.filter(fn(ring) { ring.is_hole }).length(), 1)
  assert_grid_rings(mask, rings)
  assert_raster_matches(mask, rings, "hole with island")
}

///|
test "a connected mask can touch all four image edges" {
  let mask = mask_from_rows(["##..", ".#..", ".###"])
  let rings = @trace.trace(mask)
  assert_eq(rings.length(), 1)
  assert_false(rings[0].is_hole)
  assert_grid_rings(mask, rings)
  assert_raster_matches(mask, rings, "border touching mask")
}

///|
test "an all background mask yields no contours" {
  let rings = @trace.trace(mask_from_rows(["...", "..."]))
  assert_true(rings.is_empty())
}

///|
test "invalid dimensions and inconsistent pixel counts are rejected" {
  let masks : Array[@trace.Mask] = [
    { width: 0, height: 1, pixels: [], },
    { width: 1, height: -1, pixels: [], },
    { width: 2, height: 2, pixels: [true], },
    { width: 1, height: 1, pixels: [true, false], },
    { width: 65536, height: 65536, pixels: [], },
  ]
  for mask in masks {
    let rejected = try {
      ignore(@trace.trace(mask))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
}
