///|
/// An integer vertex on the pixel grid, with x rightward and y downward.
#derive(Eq, Debug)
pub(all) struct Point {
  x : Int32
  y : Int32
}

///|
pub extend Point with Eq::{equal, not_equal}

///|
pub extend Point with Debug::{to_repr}

///|
/// A row-major binary image. A true pixel belongs to the foreground.
#derive(Debug)
pub(all) struct Mask {
  width : Int32
  height : Int32
  pixels : Array[Bool]
}

///|
pub extend Mask with Debug::{to_repr}

///|
/// A closed contour whose last vertex connects implicitly to its first vertex.
/// Outer contours are clockwise. Hole contours are counterclockwise.
/// A contour can touch itself at a vertex shared by pixel corners.
#derive(Debug)
pub(all) struct Ring {
  points : Array[Point]
  is_hole : Bool
}

///|
pub extend Ring with Debug::{to_repr}

///|
#derive(Debug)
pub(all) suberror TraceError {
  InvalidDimensions(Int32, Int32)
  InvalidPixelCount(Int32, Int32)
}

///|
pub extend TraceError with Debug::{to_repr}

///|
/// The foreground pixel and edge direction: east, south, west, north in order.
#derive(Eq)
priv struct BoundaryEdge {
  x : Int32
  y : Int32
  direction : Int32
}

///|
fn BoundaryEdge::start(self : BoundaryEdge) -> Point {
  match self.direction {
    0 => { x: self.x, y: self.y, }
    1 => { x: self.x + 1, y: self.y, }
    2 => { x: self.x + 1, y: self.y + 1, }
    _ => { x: self.x, y: self.y + 1, }
  }
}

///|
priv struct Raster[T] {
  width : Int32
  height : Int32
  pixels : Array[T]
  visited : FixedArray[Byte]
}

///|
fn[T : Eq] Raster::has_label(
  self : Raster[T],
  x : Int32,
  y : Int32,
  label : T,
) -> Bool {
  x >= 0 &&
  x < self.width &&
  y >= 0 &&
  y < self.height &&
  self.pixels[y * self.width + x] == label
}

///|
fn[T : Eq] Raster::exposed_sides(
  self : Raster[T],
  x : Int32,
  y : Int32,
  label : T,
) -> Int32 {
  let mut sides = 0
  if !self.has_label(x, y - 1, label) {
    sides = sides | 1
  }
  if !self.has_label(x + 1, y, label) {
    sides = sides | 2
  }
  if !self.has_label(x, y + 1, label) {
    sides = sides | 4
  }
  if !self.has_label(x - 1, y, label) {
    sides = sides | 8
  }
  sides
}

///|
fn[T : Eq] BoundaryEdge::next(
  self : BoundaryEdge,
  raster : Raster[T],
  label : T,
) -> BoundaryEdge {
  let (dx, dy) = match self.direction {
    0 => (1, 0)
    1 => (0, 1)
    2 => (-1, 0)
    _ => (0, -1)
  }
  let x = self.x + dx
  let y = self.y + dy
  // At a diagonal contact, turning right keeps the two foreground corners apart.
  if !raster.has_label(x, y, label) {
    { x: self.x, y: self.y, direction: (self.direction + 1) % 4, }
  } else if raster.has_label(x + dy, y - dx, label) {
    { x: x + dy, y: y - dx, direction: (self.direction + 3) % 4, }
  } else {
    { x, y, direction: self.direction, }
  }
}

///|
fn[T : Eq] walk_boundary(
  first : BoundaryEdge,
  raster : Raster[T],
  label : T,
) -> Ring {
  let points = [first.start()]
  let mut signed_area = 0L
  let mut edge = first
  while true {
    let index = edge.y * raster.width + edge.x
    let visited = raster.visited[index].to_int() | (1 << edge.direction)
    raster.visited[index] = visited.to_byte()
    // Integrate x dy along the unit vertical edges to obtain the signed area.
    match edge.direction {
      1 => signed_area = signed_area + (edge.x + 1).to_int64()
      3 => signed_area = signed_area - edge.x.to_int64()
      _ => ()
    }
    let next = edge.next(raster, label)
    if next == first {
      if edge.direction == first.direction {
        let _ = points.remove(0)
      }
      break
    }
    if next.direction != edge.direction {
      points.push(next.start())
    }
    edge = next
  }
  { points, is_hole: signed_area < 0L, }
}

///|
fn[T : Eq] trace_raster(
  width : Int32,
  height : Int32,
  pixels : Array[T],
  background : T,
  emit : (T, Ring) -> Unit,
) -> Unit raise TraceError {
  let pixel_count = width.to_int64() * height.to_int64()
  if width <= 0 || height <= 0 || pixel_count > 2147483647L {
    raise InvalidDimensions(width, height)
  }
  if pixels.length().to_int64() != pixel_count {
    raise InvalidPixelCount(pixel_count.to_int(), pixels.length())
  }
  let raster : Raster[T] = {
    width,
    height,
    pixels,
    visited: FixedArray::make(pixels.length(), b'\x00'),
  }
  for y in 0..<height {
    for x in 0..<width {
      let index = y * width + x
      let label = pixels[index]
      if label == background {
        continue
      }
      let sides = raster.exposed_sides(x, y, label)
      if sides == 0 {
        continue
      }
      for direction in 0..<4 {
        let side = 1 << direction
        if (sides & side) != 0 && (raster.visited[index].to_int() & side) == 0 {
          let ring = walk_boundary({ x, y, direction, }, raster, label)
          emit(label, ring)
        }
      }
    }
  }
}

///|
/// Traces foreground boundaries using four-connected foreground and
/// eight-connected background. Rings appear in row-major edge discovery order.
pub fn trace(mask : Mask) -> Array[Ring] raise TraceError {
  let rings = []
  trace_raster(mask.width, mask.height, mask.pixels, false, fn(_, ring) {
    rings.push(ring)
  })
  rings
}
