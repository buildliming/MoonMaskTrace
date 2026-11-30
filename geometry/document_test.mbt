///|
test "binary geometry round trips a hole with its integer vertices" {
  let document = @geometry.from_mask({
    width: 3,
    height: 3,
    pixels: [true, true, true, true, false, true, true, true, true],
  })
  let encoded = @geometry.encode(document)
  let decoded = @geometry.decode(encoded[:])
  assert_eq(@geometry.encode(decoded), encoded)
  assert_true(decoded.kind is @geometry.Binary)
  assert_eq(decoded.layers.length(), 1)
  assert_eq(decoded.layers[0].rings.length(), 2)
  assert_true(decoded.layers[0].rings[1].is_hole)
}

///|
test "label geometry retains category IDs with a nonzero background" {
  let doc = @geometry.from_labels(2, 2, [17, 0, 255, 17], background=17)
  let encoded = @geometry.encode(doc)
  let decoded = @geometry.decode(encoded[:])
  assert_true(decoded.kind is @geometry.Labels)
  assert_eq(decoded.background, 17)
  assert_eq(decoded.layers.map(fn(layer) { layer.label }), [0, 255])
  assert_eq(@geometry.encode(decoded), encoded)
}

///|
test "geometry JSON keeps exact field order, signed numbers and empty arrays" {
  let document : @geometry.Document = {
    kind: Labels,
    width: 2147483647,
    height: 1,
    background: 17,
    layers: [
      {
        label: 255,
        rings: [
          {
            is_hole: true,
            points: [
              { x: -2147483648, y: 0, },
              { x: 2147483647, y: 0, },
              { x: 2147483647, y: 1, },
              { x: -2147483648, y: 1, },
            ],
          },
          { is_hole: false, points: [], },
        ],
      },
      { label: 0, rings: [], },
    ],
  }
  let expected =
    #|{"version":1,"kind":"labels","width":2147483647,"height":1,"background":17,"layers":[{"label":255,"rings":[{"hole":true,"points":[[-2147483648,0],[2147483647,0],[2147483647,1],[-2147483648,1]]},{"hole":false,"points":[]}]},{"label":0,"rings":[]}]}
  assert_eq(@geometry.encode(document), expected)
  let empty = @geometry.from_mask({ width: 1, height: 1, pixels: [false], })
  let expected_empty =
    #|{"version":1,"kind":"binary","width":1,"height":1,"background":0,"layers":[]}
  assert_eq(@geometry.encode(empty), expected_empty)
}

///|
test "geometry refuses an unsupported version or fractional coordinates" {
  let version =
    #|{"version":2,"kind":"binary","width":1,"height":1,"background":0,"layers":[]}
  let rejected_version = try {
    ignore(@geometry.decode(version[:]))
    false
  } catch {
    @geometry.UnsupportedVersion(2) => true
    _ => false
  }
  let fraction =
    #|{"version":1,"kind":"binary","width":1,"height":1,"background":0,"layers":[{"label":1,"rings":[{"hole":false,"points":[[0.5,0],[1,0],[1,1],[0,1]]}]}]}
  let rejected_fraction = try {
    ignore(@geometry.decode(fraction[:]))
    false
  } catch {
    @geometry.InvalidField("layers[0].rings[0].points[0][0]", _) => true
    _ => false
  }
  assert_true(rejected_version && rejected_fraction)
}

///|
test "geometry rejects duplicate categories and background conflicts" {
  let duplicate =
    #|{"version":1,"kind":"labels","width":1,"height":1,"background":0,"layers":[{"label":2,"rings":[]},{"label":2,"rings":[]}]}
  let background =
    #|{"version":1,"kind":"labels","width":1,"height":1,"background":2,"layers":[{"label":2,"rings":[]}]}
  for source in [duplicate, background] {
    let rejected = try {
      ignore(@geometry.decode(source[:]))
      false
    } catch {
      @geometry.InvalidField(_, _) => true
      _ => false
    }
    assert_true(rejected)
  }
}
