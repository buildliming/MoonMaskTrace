///|
pub(all) enum Kind {
  Binary
  Labels
}

///|
/// Pixel-grid geometry. Binary documents reserve label 0 for background and
/// label 1 for foreground. Label documents store 8-bit category IDs.
pub(all) struct Document {
  kind : Kind
  width : Int32
  height : Int32
  background : Int32
  layers : Array[@trace.LabelRings]
}

///|
pub(all) suberror DocumentError {
  InvalidJson(String)
  InvalidField(String, String)
  UnsupportedVersion(Int32)
}

///|
pub fn from_mask(mask : @trace.Mask) -> Document raise @trace.TraceError {
  let rings = @trace.trace(mask)
  let layers : Array[@trace.LabelRings] = if rings.is_empty() {
    []
  } else {
    [{ label: 1, rings, }]
  }
  {
    kind: Binary,
    width: mask.width,
    height: mask.height,
    background: 0,
    layers,
  }
}

///|
pub fn from_labels(
  width : Int32,
  height : Int32,
  pixels : Array[Int32],
  background~ : Int32 = 0,
) -> Document raise {
  let background = category_id(background, "background")
  for index, label in pixels {
    if label < 0 || label > 255 {
      raise InvalidField("pixels[\{index}]", "category ID must be 0..255")
    }
  }
  let layers = @trace.trace_labels(width, height, pixels, background~)
  { kind: Labels, width, height, background, layers, }
}

///|
/// Serialize the versioned geometry document. Vertices are pixel corners and
/// the last vertex of each ring connects implicitly to its first vertex.
pub fn encode(document : Document) -> String {
  let kind = match document.kind {
    Binary => "binary"
    Labels => "labels"
  }
  let output = StringBuilder()
  output.write_string(
    "{\"version\":1,\"kind\":\"\{kind}\",\"width\":\{document.width},\"height\":\{document.height},\"background\":\{document.background},\"layers\":[",
  )
  for layer_index, layer in document.layers {
    if layer_index > 0 {
      output.write_char(',')
    }
    output.write_string("{\"label\":\{layer.label},\"rings\":[")
    for ring_index, ring in layer.rings {
      if ring_index > 0 {
        output.write_char(',')
      }
      output.write_string("{\"hole\":\{ring.is_hole},\"points\":[")
      for point_index, point in ring.points {
        let separator = if point_index == 0 { "" } else { "," }
        output.write_string("\{separator}[\{point.x},\{point.y}]")
      }
      output.write_string("]}")
    }
    output.write_string("]}")
  }
  output.write_string("]}")
  output.to_string()
}

///|
fn field(value : Json, key : String, at : String) -> Json raise DocumentError {
  if value is Object(fields) && fields.get(key) is Some(found) {
    found
  } else {
    raise InvalidField("\{at}.\{key}", "missing field")
  }
}

///|
fn integer(value : Json, at : String) -> Int32 raise DocumentError {
  guard value is Number(number, ..) &&
    number >= -2147483648.0 &&
    number <= 2147483647.0 else {
    raise InvalidField(at, "expected a 32-bit integer")
  }
  let result = number.to_int()
  if result.to_double() != number {
    raise InvalidField(at, "expected an integer")
  }
  result
}

///|
fn items(value : Json, at : String) -> Array[Json] raise DocumentError {
  guard value is Array(items) else {
    raise InvalidField(at, "expected an array")
  }
  items
}

///|
fn category_id(label : Int32, at : String) -> Int32 raise DocumentError {
  if label < 0 || label > 255 {
    raise InvalidField(at, "category ID must be 0..255")
  }
  label
}

///|
fn decode_ring(value : Json, at : String) -> @trace.Ring raise DocumentError {
  let points_at = "\{at}.points"
  let raw_points = items(field(value, "points", at), points_at)
  if raw_points.length() < 4 {
    raise InvalidField(points_at, "a ring needs at least four vertices")
  }
  let points : Array[@trace.Point] = []
  for index, raw_point in raw_points {
    let point_at = "\{points_at}[\{index}]"
    guard raw_point is Array([x, y]) else {
      raise InvalidField(point_at, "expected [x, y]")
    }
    points.push({
      x: integer(x, "\{point_at}[0]"),
      y: integer(y, "\{point_at}[1]"),
    })
  }
  let is_hole = match field(value, "hole", at) {
    True => true
    False => false
    _ => raise InvalidField("\{at}.hole", "expected a boolean")
  }
  { points, is_hole, }
}

///|
/// Parse version 1. Rasterization separately validates ring geometry and
/// detects overlap between categories before creating an image.
pub fn decode(source : StringView) -> Document raise DocumentError {
  let value = @json.parse(source) catch {
    error => raise InvalidJson(error.to_string())
  }
  let version = integer(field(value, "version", "$"), "version")
  if version != 1 {
    raise UnsupportedVersion(version)
  }
  let kind = match field(value, "kind", "$") {
    String("binary") => Binary
    String("labels") => Labels
    _ => raise InvalidField("kind", "expected binary or labels")
  }
  let width = integer(field(value, "width", "$"), "width")
  let height = integer(field(value, "height", "$"), "height")
  if width <= 0 ||
    height <= 0 ||
    width.to_int64() * height.to_int64() > 2147483647L {
    raise InvalidField("width/height", "invalid raster dimensions")
  }
  let background = category_id(
    integer(field(value, "background", "$"), "background"),
    "background",
  )
  if kind is Binary && background != 0 {
    raise InvalidField("background", "binary geometry uses background 0")
  }
  let raw_layers = items(field(value, "layers", "$"), "layers")
  let included = FixedArray::make(256, false)
  let layers : Array[@trace.LabelRings] = []
  for index, raw_layer in raw_layers {
    let at = "layers[\{index}]"
    let label = category_id(
      integer(field(raw_layer, "label", at), "\{at}.label"),
      "\{at}.label",
    )
    if label == background || included[label] || (kind is Binary && label != 1) {
      raise InvalidField("\{at}.label", "duplicate or incompatible label")
    }
    included[label] = true
    let rings = []
    for
      ring_index, raw_ring in items(
        field(raw_layer, "rings", at),
        "\{at}.rings",
      ) {
      rings.push(decode_ring(raw_ring, "\{at}.rings[\{ring_index}]"))
    }
    layers.push({ label, rings, })
  }
  { kind, width, height, background, layers, }
}
