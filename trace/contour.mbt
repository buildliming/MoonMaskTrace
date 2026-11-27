///|
/// An integer vertex on the pixel grid, with x rightward and y downward.
pub(all) struct Point {
  x : Int
  y : Int
} derive(Eq, Debug)

///|
pub extend Point with Eq::{equal, not_equal}

///|
pub extend Point with Debug::{to_repr}

///|
/// A row-major binary image. A true pixel belongs to the foreground.
pub(all) struct Mask {
  width : Int
  height : Int
  pixels : Array[Bool]
} derive(Debug)

///|
pub extend Mask with Debug::{to_repr}

///|
/// A closed contour whose last vertex connects implicitly to its first vertex.
/// Outer contours are clockwise. Hole contours are counterclockwise.
/// A contour can touch itself at a vertex shared by pixel corners.
pub(all) struct Ring {
  points : Array[Point]
  is_hole : Bool
} derive(Debug)

///|
pub extend Ring with Debug::{to_repr}

///|
pub(all) suberror TraceError {
  InvalidDimensions(Int, Int)
  InvalidPixelCount(Int, Int)
} derive(Debug)

///|
pub extend TraceError with Debug::{to_repr}

///|
/// The foreground pixel and edge direction: east, south, west, north in order.
priv struct BoundaryEdge {
  x : Int
  y : Int
  direction : Int
} derive(Eq)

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
fn boundary_edges(mask : Mask) -> Array[Int] {
  let edges = Array::make(mask.pixels.length(), 0)
  for y in 0..<mask.height {
    for x in 0..<mask.width {
      let index = y * mask.width + x
      if mask.pixels[index] {
        let mut flags = 0
        if y == 0 || !mask.pixels[index - mask.width] {
          flags = flags | 1
        }
        if x == mask.width - 1 || !mask.pixels[index + 1] {
          flags = flags | 2
        }
        if y == mask.height - 1 || !mask.pixels[index + mask.width] {
          flags = flags | 4
        }
        if x == 0 || !mask.pixels[index - 1] {
          flags = flags | 8
        }
        edges[index] = flags
      }
    }
  }
  edges
}

///|
fn BoundaryEdge::next(
  self : BoundaryEdge,
  edges : Array[Int],
  width : Int,
) -> BoundaryEdge {
  let right = (self.direction + 1) % 4
  // At a diagonal contact, turning right keeps the two foreground corners apart.
  if (edges[self.y * width + self.x] & (1 << right)) != 0 {
    return { x: self.x, y: self.y, direction: right, }
  }
  // The first step moves to the next foreground pixel along the edge. Without a
  // right turn that pixel is in bounds, and either its straight or diagonal edge
  // continues this boundary.
  let (dx, dy) = match self.direction {
    0 => (1, 0)
    1 => (0, 1)
    2 => (-1, 0)
    _ => (0, -1)
  }
  let x = self.x + dx
  let y = self.y + dy
  if (edges[y * width + x] & (1 << self.direction)) != 0 {
    { x, y, direction: self.direction, }
  } else {
    { x: x + dy, y: y - dx, direction: (self.direction + 3) % 4, }
  }
}

///|
fn walk_boundary(first : BoundaryEdge, edges : Array[Int], width : Int) -> Ring {
  let points = [first.start()]
  let mut signed_area = 0L
  let mut edge = first
  while true {
    let index = edge.y * width + edge.x
    // The low bits store the original topology. The high bits mark traversal.
    edges[index] = edges[index] | (1 << (edge.direction + 4))
    // Integrate x dy along the unit vertical edges to obtain the signed area.
    match edge.direction {
      1 => signed_area = signed_area + (edge.x + 1).to_int64()
      3 => signed_area = signed_area - edge.x.to_int64()
      _ => ()
    }
    let next = edge.next(edges, width)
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
/// Traces foreground boundaries using four-connected foreground and
/// eight-connected background. Rings appear in row-major edge discovery order.
pub fn trace(mask : Mask) -> Array[Ring] raise TraceError {
  let pixel_count = mask.width.to_int64() * mask.height.to_int64()
  if mask.width <= 0 || mask.height <= 0 || pixel_count > 2147483647L {
    raise InvalidDimensions(mask.width, mask.height)
  }
  if mask.pixels.length().to_int64() != pixel_count {
    raise InvalidPixelCount(pixel_count.to_int(), mask.pixels.length())
  }
  let edges = boundary_edges(mask)
  let rings = []
  for y in 0..<mask.height {
    for x in 0..<mask.width {
      let index = y * mask.width + x
      if edges[index] != 0 {
        for direction in 0..<4 {
          let flags = edges[index]
          if (flags & (1 << direction)) != 0 &&
            (flags & (1 << (direction + 4))) == 0 {
            rings.push(walk_boundary({ x, y, direction, }, edges, mask.width))
          }
        }
      }
    }
  }
  rings
}
