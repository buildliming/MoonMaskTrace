///|
let max_adaptive_pixels : Int32 = 12000000

///|
fn check_adaptive_parameters(
  count : Int32,
  radius : Int32,
  bias : Int32,
) -> Unit raise MaskError {
  if radius <= 0 || bias < 0 || bias > 255 {
    raise InvalidAdaptiveParameters(radius, bias)
  }
  if count > max_adaptive_pixels {
    raise AdaptiveImageTooLarge(count, max_adaptive_pixels)
  }
}

///|
fn prefix_at(
  table : FixedArray[UInt32],
  width : Int32,
  x : Int32,
  y : Int32,
) -> UInt32 {
  if x < 0 || y < 0 {
    0U
  } else {
    table[y * width + x]
  }
}

///|
fn rectangle_sum(
  table : FixedArray[UInt32],
  width : Int32,
  left : Int32,
  top : Int32,
  right : Int32,
  bottom : Int32,
) -> UInt32 {
  let right_strip = prefix_at(table, width, right, bottom) -
    prefix_at(table, width, right, top - 1)
  let left_strip = prefix_at(table, width, left - 1, bottom) -
    prefix_at(table, width, left - 1, top - 1)
  right_strip - left_strip
}

///|
fn adaptive_mask(
  pixels : Bytes,
  width : Int32,
  height : Int32,
  radius : Int32,
  bias : Int32,
) -> Array[Bool] {
  let count = width * height
  // The size cap keeps 255 * count below UInt32's maximum. Without padding,
  // the two integral images use one entry per pixel even for single rows.
  let luma_prefix = FixedArray::make(count, 0U)
  let visible_prefix = FixedArray::make(count, 0U)
  for y in 0..<height {
    let row = y * width
    let mut luma_in_row = 0U
    let mut visible_in_row = 0U
    for x in 0..<width {
      let index = row + x
      let offset = index * 4
      if pixels[offset + 3].to_int() != 0 {
        luma_in_row += luma_at(pixels, offset).reinterpret_as_uint()
        visible_in_row += 1U
      }
      luma_prefix[index] = luma_in_row + prefix_at(luma_prefix, width, x, y - 1)
      visible_prefix[index] = visible_in_row +
        prefix_at(visible_prefix, width, x, y - 1)
    }
  }
  let foreground = Array::make(count, false)
  for y in 0..<height {
    let top = y - radius.min(y)
    let bottom = y + radius.min(height - 1 - y)
    for x in 0..<width {
      let index = y * width + x
      let offset = index * 4
      if pixels[offset + 3].to_int() != 0 {
        let left = x - radius.min(x)
        let right = x + radius.min(width - 1 - x)
        let sum = rectangle_sum(luma_prefix, width, left, top, right, bottom)
        let visible = rectangle_sum(
          visible_prefix, width, left, top, right, bottom,
        )
        let adjusted = (luma_at(pixels, offset) + bias).to_int64()
        foreground[index] = adjusted * visible.to_int64() < sum.to_int64()
      }
    }
  }
  foreground
}
