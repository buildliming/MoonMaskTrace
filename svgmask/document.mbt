///|
priv struct SvgReader {
  text : StringView
  mut offset : Int32
}

///|
fn xml_space(unit : UInt16) -> Bool {
  match unit {
    9 | 10 | 13 | 32 => true
    _ => false
  }
}

///|
fn SvgReader::skip_space(self : SvgReader) -> Unit {
  while self.offset < self.text.length() && xml_space(self.text[self.offset]) {
    self.offset += 1
  }
}

///|
fn SvgReader::accept(self : SvgReader, prefix : StringView) -> Bool {
  if self.text[self.offset:].has_prefix(prefix) {
    self.offset += prefix.length()
    true
  } else {
    false
  }
}

///|
fn SvgReader::expect(
  self : SvgReader,
  prefix : StringView,
) -> Unit raise SvgError {
  if !self.accept(prefix) {
    raise InvalidSvg("expected \{prefix} at offset \{self.offset}")
  }
}

///|
fn SvgReader::skip_trivia(self : SvgReader) -> Unit raise SvgError {
  while true {
    self.skip_space()
    if !self.accept("<!--") {
      break
    }
    guard self.text[self.offset:].find("--") is Some(length) else {
      raise InvalidSvg("unterminated XML comment")
    }
    self.offset += length
    self.expect("-->")
  }
}

///|
fn xml_name_start(unit : UInt16) -> Bool {
  (unit >= 65 && unit <= 90) ||
  (unit >= 97 && unit <= 122) ||
  unit == 95 ||
  unit == 58
}

///|
fn SvgReader::read_name(self : SvgReader) -> String raise SvgError {
  let start = self.offset
  guard start < self.text.length() && xml_name_start(self.text[start]) else {
    raise InvalidSvg("expected an XML name at offset \{start}")
  }
  self.offset += 1
  while self.offset < self.text.length() {
    let unit = self.text[self.offset]
    if !xml_name_start(unit) &&
      !(unit >= 48 && unit <= 57) &&
      unit != 45 &&
      unit != 46 {
      break
    }
    self.offset += 1
  }
  self.text[start:self.offset].to_owned()
}

///|
fn SvgReader::read_attribute(self : SvgReader) -> StringView raise SvgError {
  self.skip_space()
  self.expect("=")
  self.skip_space()
  guard self.offset < self.text.length() else {
    raise InvalidSvg("missing attribute value")
  }
  let quote = self.text[self.offset]
  if quote != 34 && quote != 39 {
    raise InvalidSvg("attribute values must be quoted")
  }
  self.offset += 1
  let start = self.offset
  while self.offset < self.text.length() {
    let unit = self.text[self.offset]
    if unit == quote {
      let value = self.text[start:self.offset]
      self.offset += 1
      return value
    }
    if unit == 60 || unit == 38 || (unit < 32 && !xml_space(unit)) {
      raise InvalidSvg(
        "XML entities and invalid attribute characters are unsupported",
      )
    }
    self.offset += 1
  }
  raise InvalidSvg("unterminated attribute value")
}

///|
fn SvgReader::read_attributes(
  self : SvgReader,
  allowed : ArrayView[String],
  declaration~ : Bool = false,
) -> (Map[String, StringView], Bool) raise SvgError {
  let attributes : Map[String, StringView] = Map([])
  while true {
    let before_space = self.offset
    self.skip_space()
    if declaration {
      if self.accept("?>") {
        return (attributes, true)
      }
    } else {
      if self.accept("/>") {
        return (attributes, true)
      }
      if self.accept(">") {
        return (attributes, false)
      }
    }
    if self.offset == before_space {
      raise InvalidSvg(
        "expected whitespace before an attribute at offset \{self.offset}",
      )
    }
    let name = self.read_name()
    if !allowed.contains(name) {
      raise InvalidSvg("unsupported attribute \{name}")
    }
    if attributes.contains(name) {
      raise InvalidSvg("duplicate attribute \{name}")
    }
    attributes[name] = self.read_attribute()
  }
  abort("unreachable")
}

///|
fn SvgReader::read_declaration(self : SvgReader) -> Unit raise SvgError {
  let (attributes, _) = self.read_attributes(
    ["version", "encoding", "standalone"],
    declaration=true,
  )
  match attributes.keys().to_array() {
    ["version"]
    | ["version", "encoding"]
    | ["version", "standalone"]
    | ["version", "encoding", "standalone"] => ()
    _ => raise InvalidSvg("invalid XML declaration")
  }
  guard attributes.get("version") is Some(version) && version == "1.0" else {
    raise InvalidSvg("only XML version 1.0 is supported")
  }
  if attributes.get("encoding") is Some(encoding) &&
    !encoding.equal_ignore_ascii_case("utf-8") {
    raise InvalidSvg("only UTF-8 XML encoding is supported")
  }
  if attributes.get("standalone") is Some(standalone) &&
    standalone != "yes" &&
    standalone != "no" {
    raise InvalidSvg("invalid XML standalone declaration")
  }
}

///|
fn SvgReader::close_element(
  self : SvgReader,
  name : String,
) -> Unit raise SvgError {
  self.expect("</")
  if self.read_name() != name {
    raise InvalidSvg("expected the closing \{name} element")
  }
  self.skip_space()
  self.expect(">")
}

///|
fn trim_xml_space(value : StringView) -> StringView {
  let reader = SvgReader::{ text: value, offset: 0, }
  reader.skip_space()
  let mut end = value.length()
  while end > reader.offset && xml_space(value[end - 1]) {
    end -= 1
  }
  value[reader.offset:end]
}

///|
fn unsigned_decimal(value : StringView, maximum : Int32) -> Int32? {
  if value.is_empty() || !value.all(fn(c) { c is ('0'..<='9') }) {
    return None
  }
  let result = @string.parse_int(value, radix=10) catch { _ => return None }
  if result > maximum {
    None
  } else {
    Some(result)
  }
}

///|
fn read_canvas_dimension(
  attributes : Map[String, StringView],
  name : String,
) -> Int32 raise SvgError {
  guard attributes.get(name) is Some(value) &&
    unsigned_decimal(trim_xml_space(value), 2147483647) is Some(dimension) &&
    dimension > 0 else {
    raise InvalidSvg("\{name} must be a positive integer")
  }
  dimension
}

///|
fn valid_view_box(value : StringView, width : Int32, height : Int32) -> Bool {
  let reader = SvgReader::{ text: value, offset: 0, }
  for index, expected in [0, 0, width, height] {
    let before_space = reader.offset
    reader.skip_space()
    if index > 0 {
      if reader.accept(",") {
        reader.skip_space()
      } else if reader.offset == before_space {
        return false
      }
    }
    let start = reader.offset
    while reader.offset < value.length() &&
          !xml_space(value[reader.offset]) &&
          value[reader.offset] != 44 {
      reader.offset += 1
    }
    if unsigned_decimal(value[start:reader.offset], 2147483647) !=
      Some(expected) {
      return false
    }
  }
  reader.skip_space()
  reader.offset == value.length()
}

///|
fn valid_percentage(value : StringView) -> Bool {
  trim_xml_space(value).strip_suffix("%") is Some(number) &&
  unsigned_decimal(number, 100) is Some(_)
}

///|
fn solid_fill(value : StringView) -> Bool {
  let value = trim_xml_space(value)
  if value.length() > 64 {
    return false
  }
  if value.strip_prefix("#") is Some(hex) {
    return (hex.length() == 3 || hex.length() == 6) &&
      hex.all(fn(c) { c is ('0'..<='9' | 'a'..<='f' | 'A'..<='F') })
  }
  if value.strip_prefix("hsl(") is Some(rest) &&
    rest.strip_suffix(")") is Some(components) &&
    components.split(",").to_array() is [hue, saturation, lightness] {
    return unsigned_decimal(trim_xml_space(hue), 360) is Some(_) &&
      valid_percentage(saturation) &&
      valid_percentage(lightness)
  }
  if value.strip_prefix("rgb(") is Some(rest) &&
    rest.strip_suffix(")") is Some(components) &&
    components.split(",").to_array() is [red, green, blue] {
    return [red, green, blue].all(fn(channel) {
      unsigned_decimal(trim_xml_space(channel), 255) is Some(_)
    })
  }
  match value.to_lower().to_owned() {
    "black"
    | "silver"
    | "gray"
    | "grey"
    | "white"
    | "maroon"
    | "red"
    | "purple"
    | "fuchsia"
    | "green"
    | "lime"
    | "olive"
    | "yellow"
    | "navy"
    | "blue"
    | "teal"
    | "aqua"
    | "cyan"
    | "magenta"
    | "orange" => true
    _ => false
  }
}

///|
fn category_attribute(
  value : StringView,
  name : String,
) -> Int32 raise SvgError {
  guard unsigned_decimal(trim_xml_space(value), 255) is Some(id) else {
    raise InvalidSvg("\{name} must be an integer in 0..255")
  }
  id
}

///|
/// Read the MoonMaskTrace SVG subset. Canvas dimensions and a matching origin-zero
/// viewBox are required. Filled paths must follow even-odd pixel-grid geometry.
/// For label SVGs, an explicit background overrides the root metadata.
pub fn decode(
  text : StringView,
  background? : Int32,
) -> @geometry.Document raise SvgError {
  let reader = SvgReader::{ text, offset: 0, }
  ignore(reader.accept("\u{feff}"))
  if reader.accept("<?xml") {
    reader.read_declaration()
  }
  reader.skip_trivia()
  reader.expect("<")
  if reader.read_name() != "svg" {
    raise InvalidSvg("expected an svg root element")
  }
  let (root, closed) = reader.read_attributes([
    "xmlns", "width", "height", "viewBox", "data-background",
  ])
  guard root.get("xmlns") is Some(namespace_uri) &&
    namespace_uri == "http://www.w3.org/2000/svg" else {
    raise InvalidSvg("expected the SVG namespace on the root element")
  }
  let width = read_canvas_dimension(root, "width")
  let height = read_canvas_dimension(root, "height")
  if width.to_int64() * height.to_int64() > 2147483647L {
    raise InvalidSvg("canvas dimensions exceed the pixel index range")
  }
  guard root.get("viewBox") is Some(view_box) &&
    valid_view_box(view_box, width, height) else {
    raise InvalidSvg(
      "viewBox must be 0 0 width height with matching integer dimensions",
    )
  }
  let declared_background = match root.get("data-background") {
    Some(value) => Some(category_attribute(value, "data-background"))
    None => None
  }
  let background = background.unwrap_or(declared_background.unwrap_or(0))
  if background < 0 || background > 255 {
    raise InvalidSvg("background must be an integer in 0..255")
  }
  let mut labels = declared_background is Some(_)
  let layers : Array[@trace.LabelRings] = []
  let included = FixedArray::make(256, false)
  if !closed {
    while true {
      reader.skip_trivia()
      if reader.text[reader.offset:].has_prefix("</") {
        reader.close_element("svg")
        break
      }
      reader.expect("<")
      let node = reader.read_name()
      if node != "path" {
        raise InvalidSvg("unsupported SVG element \{node}")
      }
      let (path, self_closed) = reader.read_attributes([
        "fill-rule", "d", "data-label", "fill",
      ])
      guard path.get("fill-rule") is Some(rule) && rule == "evenodd" else {
        raise InvalidSvg("each path must use fill-rule=evenodd")
      }
      if path.get("fill") is Some(paint) && !solid_fill(paint) {
        raise InvalidSvg("path fill must be an opaque solid color")
      }
      let label = match path.get("data-label") {
        Some(value) => {
          if !labels && !layers.is_empty() {
            raise InvalidSvg("cannot mix labeled and unlabeled paths")
          }
          labels = true
          let label = category_attribute(value, "data-label")
          if label == background || included[label] {
            raise InvalidSvg("label \{label} repeats or matches the background")
          }
          included[label] = true
          label
        }
        None => {
          if labels {
            raise InvalidSvg("each path in a labeled SVG needs a data-label")
          }
          if !layers.is_empty() {
            raise InvalidSvg("binary SVG allows one unlabeled compound path")
          }
          1
        }
      }
      guard path.get("d") is Some(data) else {
        raise InvalidSvg("missing path data")
      }
      let rings = parse_path(data)
      if rings.is_empty() {
        raise InvalidSvg("path data must contain a closed subpath")
      }
      for ring in rings {
        if ring.points.any(fn(point) {
            point.x < 0 || point.y < 0 || point.x > width || point.y > height
          }) {
          raise InvalidSvg("path coordinates are outside the canvas")
        }
      }
      layers.push({ label, rings, })
      if !self_closed {
        reader.skip_trivia()
        reader.close_element("path")
      }
    }
  }
  reader.skip_trivia()
  if reader.offset != text.length() {
    raise InvalidSvg("unexpected content after svg root")
  }
  if !labels && background != 0 {
    raise InvalidSvg("binary SVG has an implicit background of 0")
  }
  {
    kind: if labels {
      Labels
    } else {
      Binary
    },
    width,
    height,
    background,
    layers,
  }
}
