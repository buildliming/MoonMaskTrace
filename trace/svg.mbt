///|
/// Render the rings returned by `trace` as one editable SVG path.
/// Use the dimensions of the original mask. The even-odd fill rule preserves
/// holes and nested foreground islands regardless of ring order.
pub fn to_svg(width : Int, height : Int, rings : Array[Ring]) -> String {
  let svg = StringBuilder()
  svg.write_string(
    "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"\{width}\" height=\"\{height}\" viewBox=\"0 0 \{width} \{height}\">\n",
  )
  if !rings.is_empty() {
    svg.write_string("  <path fill=\"black\" fill-rule=\"evenodd\" d=\"")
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
  svg.write_string("</svg>\n")
  svg.to_string()
}
