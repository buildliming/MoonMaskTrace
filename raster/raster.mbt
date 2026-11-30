///|
#derive(Debug)
pub(all) suberror RasterError {
  InvalidDimensions(Int32, Int32)
  InvalidWindow(Int32, Int32, Int32, Int32)
  InvalidPixelCount(Int32, Int32)
  DimensionMismatch(Int32, Int32, Int32, Int32)
  InvalidRing(Int32, String)
  DuplicateLabel(Int32)
  BackgroundLabel(Int32)
  OverlappingLabels(Int32, Int32, Int32, Int32)
}

///|
pub extend RasterError with Debug::{to_repr}

///|
/// A half-open pixel rectangle in the source canvas.
#derive(Debug)
pub(all) struct Window {
  x : Int32
  y : Int32
  width : Int32
  height : Int32
}

///|
pub extend Window with Debug::{to_repr}

///|
fn checked_pixel_count(
  width : Int32,
  height : Int32,
) -> Int32 raise RasterError {
  let count = width.to_int64() * height.to_int64()
  if width <= 0 || height <= 0 || count > 2147483647L {
    raise InvalidDimensions(width, height)
  }
  count.to_int()
}

///|
fn checked_window_pixel_count(
  width : Int32,
  height : Int32,
  window : Window,
) -> Int32 raise RasterError {
  ignore(checked_pixel_count(width, height))
  // Compare by subtraction so even an out-of-range origin and size cannot
  // overflow before validation. Positive window dimensions are checked first.
  if window.x < 0 ||
    window.y < 0 ||
    window.width <= 0 ||
    window.height <= 0 ||
    window.x > width - window.width ||
    window.y > height - window.height {
    raise InvalidWindow(window.x, window.y, window.width, window.height)
  }
  window.width * window.height
}

///|
fn validate_rings(
  rings : Array[@trace.Ring],
  width : Int32,
  height : Int32,
) -> Unit raise RasterError {
  for index, ring in rings {
    let points = ring.points
    let size = points.length()
    if size < 4 {
      raise InvalidRing(index, "at least four vertices are required")
    }
    let mut area = 0L
    for i in 0..<size {
      let a = points[i]
      let b = points[(i + 1) % size]
      if a.x < 0 || a.x > width || a.y < 0 || a.y > height {
        raise InvalidRing(index, "vertex lies outside the pixel grid")
      }
      if (a.x == b.x) == (a.y == b.y) {
        raise InvalidRing(index, "edges must be nonzero and axis-aligned")
      }
      area = area + a.x.to_int64() * (b.y.to_int64() - a.y.to_int64())
    }
    if area == 0L {
      raise InvalidRing(index, "signed area is zero")
    }
  }
}

///|
/// Fills the integer-grid contours at pixel centers with the even-odd rule.
/// The last vertex connects to the first, and shared vertices are allowed.
/// Ring winding and the `is_hole` flag do not affect the fill.
/// A ring must have at least four in-bounds vertices, nonzero axis-aligned
/// edges, and nonzero signed area. An empty ring list fills no pixels.
pub fn rasterize(
  width : Int32,
  height : Int32,
  rings : Array[@trace.Ring],
) -> @trace.Mask raise RasterError {
  rasterize_window(width, height, rings, { x: 0, y: 0, width, height, })
}

///|
/// Returns only the pixels in `window`, in local row-major order. The window
/// must have positive dimensions and be entirely within the source canvas.
/// All rings are validated against the original canvas before filling.
pub fn rasterize_window(
  width : Int32,
  height : Int32,
  rings : Array[@trace.Ring],
  window : Window,
) -> @trace.Mask raise RasterError {
  let count = checked_window_pixel_count(width, height, window)
  validate_rings(rings, width, height)
  let pixels = Array::make(count, false)
  let width = window.width
  let height = window.height
  if rings.is_empty() {
    return { width, height, pixels, }
  }
  let right = window.x + width
  let bottom = window.y + height
  for ring in rings {
    let points = ring.points
    for i in 0..<points.length() {
      let a = points[i]
      let b = points[(i + 1) % points.length()]
      if a.x == b.x && a.x < right {
        let top = a.y.min(b.y).max(window.y)
        let end_y = a.y.max(b.y).min(bottom)
        if top < end_y {
          // Edges to the left affect the entire window row. Store starts and
          // ends as corner events for a two-dimensional XOR sum.
          let x = a.x.max(window.x) - window.x
          let start = (top - window.y) * width + x
          pixels[start] = !pixels[start]
          if end_y < bottom {
            let end = (end_y - window.y) * width + x
            pixels[end] = !pixels[end]
          }
        }
      }
    }
  }
  // Reuse the event buffer as the output. Each row's event prefix is the
  // change in fill parity from the already accumulated row above it.
  for y in 0..<height {
    let row = y * width
    let mut row_change = false
    for x in 0..<width {
      let index = row + x
      row_change = row_change != pixels[index]
      let above = y > 0 && pixels[index - width]
      pixels[index] = above != row_change
    }
  }
  { width, height, pixels, }
}

///|
priv struct VerticalEndpoint {
  y : Int32
  x : Int32
}

///|
fn sorted_endpoints(
  rings : Array[@trace.Ring],
  window : Window,
) -> Array[VerticalEndpoint] {
  let events : Array[VerticalEndpoint] = []
  let right = window.x + window.width
  let bottom = window.y + window.height
  for ring in rings {
    let points = ring.points
    for i in 0..<points.length() {
      let a = points[i]
      let b = points[(i + 1) % points.length()]
      if a.x == b.x && a.x < right {
        let top = a.y.min(b.y).max(window.y)
        let end = a.y.max(b.y).min(bottom)
        if top < end {
          let x = a.x.max(window.x)
          events.push({ y: top, x, })
          events.push({ y: end, x, })
        }
      }
    }
  }
  events.sort_by((a, b) => {
    if a.y == b.y {
      a.x.compare(b.x)
    } else {
      a.y.compare(b.y)
    }
  })
  events
}

///|
fn merge_crossings(
  active : Array[Int32],
  events : ArrayView[VerticalEndpoint],
  merged : Array[Int32],
) -> Unit {
  merged.clear()
  let mut i = 0
  let mut j = 0
  while j < events.length() {
    let x = events[j].x
    while i < active.length() && active[i] < x {
      merged.push(active[i])
      i += 1
    }
    let mut crosses = i < active.length() && active[i] == x
    if crosses {
      i += 1
    }
    // All starts and ends at this coordinate are parity toggles.
    while j < events.length() && events[j].x == x {
      crosses = !crosses
      j += 1
    }
    if crosses {
      merged.push(x)
    }
  }
  while i < active.length() {
    merged.push(active[i])
    i += 1
  }
}

///|
fn paint_label(
  output : Array[Int32],
  window : Window,
  layer : @trace.LabelRings,
  background : Int32,
) -> Unit raise RasterError {
  let events = sorted_endpoints(layer.rings, window)
  let right = window.x + window.width
  let mut active : Array[Int32] = []
  let mut merged : Array[Int32] = []
  let mut end = 0
  while end < events.length() {
    let start = end
    let top = events[start].y
    while end < events.length() && events[end].y == top {
      end += 1
    }
    merge_crossings(active, events[start:end], merged)
    let previous = active
    active = merged
    merged = previous
    if active.is_empty() || end == events.length() {
      continue
    }
    // Active intersections stay constant until the next endpoint row. An odd
    // count means the last filled span continues to the window's right edge.
    let bottom = events[end].y
    let span_count = active.length() / 2 + active.length() % 2
    for y in top..<bottom {
      let row = (y - window.y) * window.width
      for i in 0..<span_count {
        let start = i * 2
        let end_x = if start + 1 < active.length() {
          active[start + 1]
        } else {
          right
        }
        for x in active[start]..<end_x {
          let index = row + (x - window.x)
          if output[index] != background {
            raise OverlappingLabels(output[index], layer.label, x, y)
          }
          output[index] = layer.label
        }
      }
    }
  }
}

///|
/// Fills each label's contours under the same even-odd rule as `rasterize`.
/// Labels must be unique, differ from `background`, and fill disjoint pixels.
/// After allocating the output once, each layer sorts its vertical endpoints
/// and visits only filled pixels. The temporary scan buffers are proportional
/// to the current layer's endpoint count.
pub fn rasterize_labels(
  width : Int32,
  height : Int32,
  layers : Array[@trace.LabelRings],
  background~ : Int32 = 0,
) -> Array[Int32] raise RasterError {
  rasterize_labels_window(
    width,
    height,
    layers,
    { x: 0, y: 0, width, height, },
    background~,
  )
}

///|
/// Returns the row-major label pixels in `window`. All layers and rings are
/// validated against the source canvas. Overlap is checked only inside the
/// window and reported in source coordinates.
pub fn rasterize_labels_window(
  width : Int32,
  height : Int32,
  layers : Array[@trace.LabelRings],
  window : Window,
  background~ : Int32 = 0,
) -> Array[Int32] raise RasterError {
  let count = checked_window_pixel_count(width, height, window)
  let seen : Map[Int32, Unit] = Map([])
  for layer in layers {
    if layer.label == background {
      raise BackgroundLabel(layer.label)
    }
    if seen.contains(layer.label) {
      raise DuplicateLabel(layer.label)
    }
    seen[layer.label] = ()
    validate_rings(layer.rings, width, height)
  }
  let output = Array::make(count, background)
  for layer in layers {
    paint_label(output, window, layer, background)
  }
  output
}

///|
/// Foreground and background classification counts for two binary masks.
#derive(Debug)
pub(all) struct Comparison {
  true_positive : Int32
  true_negative : Int32
  false_positive : Int32
  false_negative : Int32
}

///|
pub extend Comparison with Debug::{to_repr}

///|
pub fn Comparison::different_pixels(self : Comparison) -> Int32 {
  self.false_positive + self.false_negative
}

///|
/// Intersection over union, or 1 when both masks have no foreground.
pub fn Comparison::iou(self : Comparison) -> Double {
  let intersection = self.true_positive.to_double()
  let union = intersection + self.different_pixels().to_double()
  if union == 0.0 {
    1.0
  } else {
    intersection / union
  }
}

///|
/// Sørensen–Dice coefficient, or 1 when both masks have no foreground.
pub fn Comparison::dice(self : Comparison) -> Double {
  let twice_intersection = 2.0 * self.true_positive.to_double()
  let foreground = twice_intersection + self.different_pixels().to_double()
  if foreground == 0.0 {
    1.0
  } else {
    twice_intersection / foreground
  }
}

///|
fn validate_mask(mask : @trace.Mask) -> Unit raise RasterError {
  let count = checked_pixel_count(mask.width, mask.height)
  if mask.pixels.length() != count {
    raise InvalidPixelCount(count, mask.pixels.length())
  }
}

///|
/// Counts differences using `expected` as the reference. Masks must have the
/// same positive dimensions and matching row-major pixel counts.
pub fn compare(
  expected : @trace.Mask,
  actual : @trace.Mask,
) -> Comparison raise RasterError {
  validate_mask(expected)
  validate_mask(actual)
  if expected.width != actual.width || expected.height != actual.height {
    raise DimensionMismatch(
      expected.width,
      expected.height,
      actual.width,
      actual.height,
    )
  }
  let mut true_positive = 0
  let mut true_negative = 0
  let mut false_positive = 0
  let mut false_negative = 0
  for i in 0..<expected.pixels.length() {
    match (expected.pixels[i], actual.pixels[i]) {
      (true, true) => true_positive += 1
      (false, false) => true_negative += 1
      (false, true) => false_positive += 1
      (true, false) => false_negative += 1
    }
  }
  { true_positive, true_negative, false_positive, false_negative, }
}
