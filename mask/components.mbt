///|
/// Area in pixels, half-open pixel bounds, and perimeter in unit pixel edges.
/// The perimeter includes both outer edges and edges bordering holes.
#derive(Debug)
pub(all) struct Component {
  area : Int32
  left : Int32
  top : Int32
  right : Int32
  bottom : Int32
  perimeter : Int64
}

///|
pub extend Component with Debug::{to_repr}

///|
/// Reports four-connected foreground components in row-major discovery order.
pub fn components(mask : @trace.Mask) -> Array[Component] raise MaskError {
  ignore(checked_mask_area(mask))
  let width = mask.width
  let height = mask.height
  let pixels = mask.pixels
  let result = []
  for_each_component(pixels, width, height, true, fn(region, _) {
    let mut left = width
    let mut top = height
    let mut right = 0
    let mut bottom = 0
    let mut perimeter = 0L
    for index in region {
      let x = index % width
      let y = index / width
      left = left.min(x)
      top = top.min(y)
      right = right.max(x + 1)
      bottom = bottom.max(y + 1)
      if x == 0 || !pixels[index - 1] {
        perimeter += 1L
      }
      if x == width - 1 || !pixels[index + 1] {
        perimeter += 1L
      }
      if y == 0 || !pixels[index - width] {
        perimeter += 1L
      }
      if y == height - 1 || !pixels[index + width] {
        perimeter += 1L
      }
    }
    result.push({ area: region.length(), left, top, right, bottom, perimeter, })
  })
  result
}
