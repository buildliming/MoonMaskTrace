///|
let neighbors_four : Array[(Int32, Int32)] = [(-1, 0), (0, -1), (1, 0), (0, 1)]

///|
let neighbors_eight : Array[(Int32, Int32)] = [
  (-1, -1),
  (0, -1),
  (1, -1),
  (-1, 0),
  (1, 0),
  (-1, 1),
  (0, 1),
  (1, 1),
]

///|
fn for_each_component(
  pixels : Array[Bool],
  width : Int32,
  height : Int32,
  foreground : Bool,
  visit : (ArrayView[Int32], Bool) -> Unit,
) -> Unit {
  let visited = FixedArray::make(pixels.length(), false)
  let pending : Array[Int32] = []
  let neighbors = if foreground { neighbors_four } else { neighbors_eight }
  for start in 0..<pixels.length() {
    if !visited[start] && pixels[start] == foreground {
      pending.clear()
      pending.push(start)
      visited[start] = true
      let mut touches_border = false
      let mut head = 0
      while head < pending.length() {
        let index = pending[head]
        head += 1
        let x = index % width
        let y = index / width
        if x == 0 || x == width - 1 || y == 0 || y == height - 1 {
          touches_border = true
        }
        for offset in neighbors {
          let (dx, dy) = offset
          let nx = x + dx
          let ny = y + dy
          if nx >= 0 && nx < width && ny >= 0 && ny < height {
            let next = ny * width + nx
            if !visited[next] && pixels[next] == foreground {
              visited[next] = true
              pending.push(next)
            }
          }
        }
      }
      visit(pending[:], touches_border)
    }
  }
}

///|
fn replace_small_components(
  pixels : Array[Bool],
  width : Int32,
  height : Int32,
  foreground : Bool,
  max_area : Int32,
) -> Unit {
  for_each_component(pixels, width, height, foreground, fn(
    region,
    touches_border,
  ) {
    if region.length() <= max_area && (foreground || !touches_border) {
      for index in region {
        pixels[index] = !foreground
      }
    }
  })
}

///|
fn checked_mask_area(mask : @trace.Mask) -> Int32 raise MaskError {
  let count = checked_pixel_count(mask.width, mask.height)
  if mask.pixels.length() != count {
    raise InvalidMaskLength(count, mask.pixels.length())
  }
  count
}

///|
/// Copies a mask, then optionally inverts it, removes four-connected foreground
/// components smaller than `min_component_area`, and fills eight-connected
/// background holes at most `max_hole_area` pixels large. Background that can
/// reach the image border stays open. Both area limits must be nonnegative.
pub fn clean(
  mask : @trace.Mask,
  invert~ : Bool = false,
  min_component_area~ : Int32 = 1,
  max_hole_area~ : Int32 = 0,
) -> @trace.Mask raise MaskError {
  let width = mask.width
  let height = mask.height
  let count = checked_mask_area(mask)
  if min_component_area < 0 || max_hole_area < 0 {
    raise InvalidAreaLimits(min_component_area, max_hole_area)
  }
  let pixels = Array::makei(count, fn(i) { mask.pixels[i] != invert })
  if min_component_area > 1 {
    replace_small_components(
      pixels,
      width,
      height,
      true,
      min_component_area - 1,
    )
  }
  if max_hole_area > 0 {
    replace_small_components(pixels, width, height, false, max_hole_area)
  }
  { width, height, pixels, }
}
