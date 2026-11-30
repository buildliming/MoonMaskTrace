///|
fn svg_document(
  width : Int32,
  height : Int32,
  background? : Int32,
) -> StringBuilder {
  let svg = StringBuilder()
  svg.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{width}\" height=\"\{height}\" viewBox=\"0 0 \{width} \{height}\"",
  )
  if background is Some(label) {
    svg.write_string(" data-background=\"\{label}\"")
  }
  svg.write_string(">\n")
  svg
}

///|
fn write_path_data(svg : StringBuilder, rings : Array[Ring]) -> Unit {
  svg.write_string(" fill-rule=\"evenodd\" d=\"")
  for ring in rings {
    if ring.points is [first, .. rest] {
      svg.write_string("M\{first.x} \{first.y}")
      for point in rest {
        svg.write_string("L\{point.x} \{point.y}")
      }
      svg.write_char('Z')
    }
  }
  svg.write_string("\"/>\n")
}

///|
/// Render the rings returned by `trace` as one editable SVG path.
/// Use the dimensions of the original mask. The even-odd fill rule preserves
/// holes and nested foreground islands regardless of ring order.
pub fn to_svg(width : Int32, height : Int32, rings : Array[Ring]) -> String {
  let svg = svg_document(width, height)
  if !rings.is_empty() {
    svg.write_string("  <path fill=\"black\"")
    write_path_data(svg, rings)
  }
  svg.write_string("</svg>\n")
  svg.to_string()
}

///|
/// Render one editable even-odd SVG path for each nonempty group.
/// The path carries its numeric label as `data-label`; fill color depends only
/// on the label ID. Supply the original background ID for SVG reimport.
pub fn labels_to_svg(
  width : Int32,
  height : Int32,
  labels : Array[LabelRings],
  background? : Int32,
) -> String {
  let svg = svg_document(width, height, background?)
  for group in labels {
    if group.rings.is_empty() {
      continue
    }
    let normalized = (group.label % 360 + 360) % 360
    let hue = normalized * 137 % 360
    svg.write_string(
      "  <path data-label=\"\{group.label}\" fill=\"hsl(\{hue}, 70%, 45%)\"",
    )
    write_path_data(svg, group.rings)
  }
  svg.write_string("</svg>\n")
  svg.to_string()
}
