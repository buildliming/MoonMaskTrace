///|
fn ring_coordinates(ring : @trace.Ring) -> Array[(Int32, Int32)] {
  ring.points.map(fn(point) { (point.x, point.y) })
}

///|
test "absolute path subpaths preserve vertices and winding" {
  let path = "M0 0L4 0 4 3 0 3Z\nM1,1L1,2 3,2 3,1Z"
  let rings = @svgmask.parse_path(path[:])
  assert_eq(rings.length(), 2)
  assert_eq(ring_coordinates(rings[0]), [(0, 0), (4, 0), (4, 3), (0, 3)])
  assert_eq(ring_coordinates(rings[1]), [(1, 1), (1, 2), (3, 2), (3, 1)])
  assert_false(rings[0].is_hole)
  assert_true(rings[1].is_hole)
}

///|
test "relative moves, repeated numbers, and signs follow the current point" {
  let path = "m1,1 3,0 0,2-3,0z m +1 +0h1,1v1 1h-2z"
  let rings = @svgmask.parse_path(path[:])
  assert_eq(ring_coordinates(rings[0]), [(1, 1), (4, 1), (4, 3), (1, 3)])
  assert_eq(ring_coordinates(rings[1]), [
    (2, 1),
    (3, 1),
    (4, 1),
    (4, 2),
    (4, 3),
    (2, 3),
  ])
}

///|
test "explicit returns are removed and subpaths can share their initial point" {
  let path = "M0 0H2 2V2H0V0Z H-2 V-2 H0 Z"
  let rings = @svgmask.parse_path(path[:])
  assert_eq(ring_coordinates(rings[0]), [(0, 0), (2, 0), (2, 2), (0, 2)])
  assert_eq(ring_coordinates(rings[1]), [(0, 0), (-2, 0), (-2, -2), (0, -2)])
  assert_true(@svgmask.parse_path(" \r\n\t"[:]).is_empty())
}

///|
test "malformed, curved, diagonal, and unclosed paths are rejected" {
  for
    path in [
      "L1 0 H2 V2 H0 Z", "M0 0H2V2H0", "M0 0H2V2H0V0", "M0 0L1 1H0Z", "M0 0H2V1H1Z",
      "M0 0C1 0 2 0 3 0Z", "M0 0H1.5V2H0Z", "M0 0H1e2V2H0Z", "M0,,0H2V2H0Z", "M,0 0H2V2H0Z",
      "M0 0L2Z", "M0 0H2V2H0,Z", "M0 0H2V2H0Z9", "M0 0H2V2H0M3 3H4V4H3Z", "M0 0H2V2H0ZZ",
      "M0 0H1 2 0Z",
    ] {
    let rejected = try {
      ignore(@svgmask.parse_path(path[:]))
      false
    } catch {
      @svgmask.InvalidPath(offset, _) => offset >= 0 && offset <= path.length()
      _ => false
    }
    if !rejected {
      fail("accepted malformed path: \{path}")
    }
  }
}

///|
test "integer and relative coordinates reject overflow and winding remains exact" {
  let exterior = "M-2147483648 -2147483648H2147483647V2147483647H-2147483648Z"
  let interior = "M-2147483648 -2147483648V2147483647H2147483647V-2147483648Z"
  assert_false(@svgmask.parse_path(exterior[:])[0].is_hole)
  assert_true(@svgmask.parse_path(interior[:])[0].is_hole)
  for
    path in [
      "M2147483647 0h1v2h-2z", "M-2147483648 0h-1v2h2z", "M2147483648 0H0V1H1Z",
      "M-9999999999999999999999999 0H1V1H0Z",
    ] {
    let rejected = try {
      ignore(@svgmask.parse_path(path[:]))
      false
    } catch {
      @svgmask.InvalidPath(_, reason) => reason.contains("32-bit range")
      _ => false
    }
    assert_true(rejected)
  }
}
