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
