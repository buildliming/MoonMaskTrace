///|
/// All rings belonging to one label, in row-major edge discovery order.
#derive(Debug)
pub(all) struct LabelRings {
  label : Int32
  rings : Array[Ring]
}

///|
pub extend LabelRings with Debug::{to_repr}

///|
/// Traces a row-major label raster in one pass plus boundary walks.
/// Each non-background label uses four-connected foreground and treats every
/// other label as background. Groups appear in ascending label order.
pub fn trace_labels(
  width : Int32,
  height : Int32,
  pixels : Array[Int32],
  background~ : Int32 = 0,
) -> Array[LabelRings] raise TraceError {
  let groups : Map[Int32, Array[Ring]] = Map([])
  trace_raster(width, height, pixels, background, fn(label, ring) {
    match groups.get(label) {
      Some(rings) => rings.push(ring)
      None => groups[label] = [ring]
    }
  })
  let labels = groups.keys().to_array()
  labels.sort()
  labels.map(fn(label) { { label, rings: groups[label], } })
}
