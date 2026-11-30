///|
test "grid transforms move pixel centers and preserve nonzero background and labels" {
  let source = @geometry.from_labels(3, 2, [1, 17, 2, 3, 4, 17], background=17)
  let cases : Array[(@geometry.Transform, Int32, Int32, Array[Int32])] = [
    (FlipX, 3, 2, [2, 17, 1, 17, 4, 3]),
    (FlipY, 3, 2, [3, 4, 17, 1, 17, 2]),
    (Rotate90, 2, 3, [3, 1, 4, 17, 17, 2]),
    (Rotate180, 3, 2, [17, 4, 3, 2, 17, 1]),
    (Rotate270, 2, 3, [2, 17, 17, 4, 1, 3]),
  ]
  let original = @geometry.encode(source)
  for entry in cases {
    let (operation, width, height, expected) = entry
    let doc = @geometry.transform(source, operation)
    assert_true(doc.kind is @geometry.Labels)
    assert_eq(doc.background, 17)
    assert_eq((doc.width, doc.height), (width, height))
    assert_eq(doc.layers.map(fn(layer) { layer.label }), [1, 2, 3, 4])
    assert_eq(
      @raster.rasterize_labels(doc.width, doc.height, doc.layers, background=17),
      expected,
    )
  }
  assert_eq(@geometry.encode(source), original)
}

///|
fn signed_ring_area(ring : @trace.Ring) -> Int64 {
  let mut area = 0L
  for i in 0..<ring.points.length() {
    let a = ring.points[i]
    let b = ring.points[(i + 1) % ring.points.length()]
    area += a.x.to_int64() * b.y.to_int64() - b.x.to_int64() * a.y.to_int64()
  }
  area
}

///|
test "mirrors preserve winding and holes, and inverse transforms retain ring anchors" {
  let source = @geometry.from_mask({
    width: 4,
    height: 3,
    pixels: [
      true, true, true, false, true, false, true, false, true, true, true, false,
    ],
  })
  let original = @geometry.encode(source)
  let mirrored = @geometry.transform(source, FlipX)
  assert_true(mirrored.kind is @geometry.Binary)
  assert_eq(mirrored.layers[0].rings.map(fn(ring) { ring.is_hole }), [
    false, true,
  ])
  assert_eq(
    mirrored.layers[0].rings.map(signed_ring_area),
    source.layers[0].rings.map(signed_ring_area),
  )
  assert_eq(@raster.rasterize(4, 3, mirrored.layers[0].rings).pixels, [
    false, true, true, true, false, true, false, true, false, true, true, true,
  ])
  assert_eq(@geometry.encode(@geometry.transform(mirrored, FlipX)), original)
  assert_eq(
    @geometry.encode(
      @geometry.transform(@geometry.transform(source, Rotate90), Rotate270),
    ),
    original,
  )
}

///|
test "transform reports a diagonal or repeated implicit closing edge" {
  let prefix =
    #|{"version":1,"kind":"binary","width":2,"height":2,"background":0,"layers":[{"label":1,"rings":[{"hole":false,"points":
  let suffix = "}]}]}"
  for points in ["[[0,0],[2,0],[2,1],[1,1]]", "[[0,0],[2,0],[2,1],[0,1],[0,0]]"] {
    let json = prefix + points + suffix
    let source = @geometry.decode(json[:])
    let rejected = try {
      ignore(@geometry.transform(source, Rotate90))
      false
    } catch {
      @geometry.InvalidField("layers[0].rings[0].points[0]", detail) =>
        detail.contains("closing edge")
      _ => false
    }
    assert_true(rejected)
  }
}
