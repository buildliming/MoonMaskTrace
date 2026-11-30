///|
/// An integer-grid reflection or clockwise rotation. `FlipX` reverses columns
/// and `FlipY` reverses rows.
pub(all) enum Transform {
  FlipX
  FlipY
  Rotate90
  Rotate180
  Rotate270
}

///|
fn in_pixel_grid(point : @trace.Point, width : Int32, height : Int32) -> Bool {
  point.x >= 0 && point.x <= width && point.y >= 0 && point.y <= height
}

///|
fn transform_ring(
  ring : @trace.Ring,
  width : Int32,
  height : Int32,
  operation : Transform,
  at : String,
) -> @trace.Ring raise DocumentError {
  let size = ring.points.length()
  if size < 4 {
    raise InvalidField(at, "a ring needs at least four vertices")
  }
  let mut previous = ring.points[size - 1]
  if !in_pixel_grid(previous, width, height) {
    raise InvalidField(
      "\{at}[\{size - 1}]",
      "vertex lies outside the pixel grid",
    )
  }
  let mut area = 0L
  for index, point in ring.points {
    if !in_pixel_grid(point, width, height) {
      raise InvalidField(
        "\{at}[\{index}]",
        "vertex lies outside the pixel grid",
      )
    }
    if (point.x == previous.x) == (point.y == previous.y) {
      let edge = if index == 0 { "closing edge" } else { "edge" }
      raise InvalidField(
        "\{at}[\{index}]",
        "\{edge} must be nonzero and axis-aligned",
      )
    }
    area += previous.x.to_int64() * (point.y - previous.y).to_int64()
    previous = point
  }
  if area == 0L {
    raise InvalidField(at, "signed area is zero")
  }
  let reverse = operation is FlipX || operation is FlipY
  let points : Array[@trace.Point] = Array::makei(size, fn(i) {
    // A reflection changes winding. Reverse the order while keeping the
    // transformed first vertex as the anchor for exact inverse transforms.
    let index = if reverse && i > 0 { size - i } else { i }
    let point = ring.points[index]
    match operation {
      FlipX => { x: width - point.x, y: point.y, }
      FlipY => { x: point.x, y: height - point.y, }
      Rotate90 => { x: height - point.y, y: point.x, }
      Rotate180 => { x: width - point.x, y: height - point.y, }
      Rotate270 => { x: point.y, y: width - point.x, }
    }
  })
  { points, is_hole: ring.is_hole, }
}

///|
/// Transforms pixel-corner coordinates and preserves each layer's label and
/// each ring's winding and hole flag. Quarter turns swap width and height.
/// A ring's closing edge is implicit and must be nonzero and axis-aligned.
pub fn transform(
  document : Document,
  operation : Transform,
) -> Document raise DocumentError {
  let width = document.width
  let height = document.height
  if width <= 0 ||
    height <= 0 ||
    width.to_int64() * height.to_int64() > 2147483647L {
    raise InvalidField("width/height", "invalid raster dimensions")
  }
  let background = category_id(document.background, "background")
  let binary = document.kind is Binary
  if binary && background != 0 {
    raise InvalidField("background", "binary geometry uses background 0")
  }
  let included = FixedArray::make(256, false)
  let layers : Array[@trace.LabelRings] = []
  for layer_index, layer in document.layers {
    let at = "layers[\{layer_index}]"
    let label = category_id(layer.label, "\{at}.label")
    if label == background || included[label] || (binary && label != 1) {
      raise InvalidField("\{at}.label", "duplicate or incompatible label")
    }
    included[label] = true
    let rings = []
    for ring_index, ring in layer.rings {
      rings.push(
        transform_ring(
          ring,
          width,
          height,
          operation,
          "\{at}.rings[\{ring_index}].points",
        ),
      )
    }
    layers.push({ label, rings, })
  }
  let (new_width, new_height) = if operation is Rotate90 ||
    operation is Rotate270 {
    (height, width)
  } else {
    (width, height)
  }
  {
    kind: document.kind,
    width: new_width,
    height: new_height,
    background,
    layers,
  }
}
