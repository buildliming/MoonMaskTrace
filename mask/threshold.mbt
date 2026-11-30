///|
/// A rule for extracting foreground pixels from an RGBA image.
pub(all) enum Threshold {
  Luma(Int32)
  Alpha(Int32)
  Otsu
  Adaptive(Int32, Int32)
}

///|
#derive(Debug)
pub(all) suberror MaskError {
  InvalidDimensions(Int32, Int32)
  InvalidRgbaLength(Int64, Int32)
  InvalidMaskLength(Int32, Int32)
  InvalidThreshold(Int32)
  InvalidAreaLimits(Int32, Int32)
  InvalidAdaptiveParameters(Int32, Int32)
  AdaptiveImageTooLarge(Int32, Int32)
}

///|
pub extend MaskError with Debug::{to_repr}

///|
fn checked_pixel_count(width : Int32, height : Int32) -> Int32 raise MaskError {
  let count = width.to_int64() * height.to_int64()
  if width <= 0 || height <= 0 || count > 2147483647L {
    raise InvalidDimensions(width, height)
  }
  count.to_int()
}

///|
fn luma_at(pixels : Bytes, offset : Int32) -> Int32 {
  let red = pixels[offset].to_int()
  let green = pixels[offset + 1].to_int()
  let blue = pixels[offset + 2].to_int()
  (red * 299 + green * 587 + blue * 114) / 1000
}

///|
fn luma_mask(pixels : Bytes, count : Int32, threshold : Int32) -> Array[Bool] {
  Array::makei(count, fn(i) {
    let offset = i * 4
    pixels[offset + 3].to_int() != 0 && luma_at(pixels, offset) < threshold
  })
}

///|
fn check_threshold(value : Int32) -> Unit raise MaskError {
  if value < 0 || value > 255 {
    raise InvalidThreshold(value)
  }
}

///|
fn otsu_cut(pixels : Bytes, count : Int32) -> Int32 {
  let histogram = Array::make(256, 0)
  let mut visible_count = 0
  let mut visible_sum = 0L
  for i in 0..<count {
    let offset = i * 4
    if pixels[offset + 3].to_int() != 0 {
      let luma = luma_at(pixels, offset)
      histogram[luma] += 1
      visible_count += 1
      visible_sum += luma.to_int64()
    }
  }
  // A uniform or empty visible image has no pair of nonempty classes.
  let mut cut = 128
  let mut best_numerator = @bigint.BigInt::from_int(0)
  let mut best_denominator = @bigint.BigInt::from_int(1)
  let total = @bigint.BigInt::from_int(visible_count)
  let sum = @bigint.BigInt::from_int64(visible_sum)
  let mut dark_count = 0
  let mut dark_sum = 0L
  for luma in 0..<255 {
    let bin_count = histogram[luma]
    if bin_count != 0 {
      dark_count += bin_count
      dark_sum += bin_count.to_int64() * luma.to_int64()
      let bright_count = visible_count - dark_count
      if bright_count == 0 {
        break
      }
      // Compare the between-class variances as exact fractions to keep ties
      // deterministic across backends. The overall normalization is constant.
      let delta = @bigint.BigInt::from_int64(dark_sum) * total -
        sum * @bigint.BigInt::from_int(dark_count)
      let numerator = delta * delta
      let denominator = @bigint.BigInt::from_int64(
        dark_count.to_int64() * bright_count.to_int64(),
      )
      if numerator * best_denominator > best_numerator * denominator {
        best_numerator = numerator
        best_denominator = denominator
        cut = luma + 1
      }
    }
  }
  cut
}

///|
/// Converts packed, row-major RGBA8 pixels into a foreground mask.
/// `Luma(t)` selects visible pixels with luma below `t`. `Alpha(t)` selects
/// pixels with alpha at least `t`. Manual thresholds range from 0 to 255.
/// `Otsu` finds the lowest cut of maximum between-class variance over visible
/// pixels and applies the luma rule. With no valid split it uses `Luma(128)`.
/// `Adaptive(radius, bias)` selects visible pixels strictly below the local
/// mean luma minus `bias`. The square window extends `radius` pixels in each
/// direction, clips to the image, and excludes transparent pixels. The radius
/// must be positive, bias must be within 0–255, and the image may contain at
/// most 12,000,000 pixels when using this mode.
pub fn from_rgba(
  width : Int32,
  height : Int32,
  pixels : Bytes,
  mode : Threshold,
) -> @trace.Mask raise MaskError {
  let count = checked_pixel_count(width, height)
  if mode is Adaptive(radius, bias) {
    check_adaptive_parameters(count, radius, bias)
  }
  let expected = count.to_int64() * 4L
  if pixels.length().to_int64() != expected {
    raise InvalidRgbaLength(expected, pixels.length())
  }
  let foreground = match mode {
    Luma(value) => {
      check_threshold(value)
      luma_mask(pixels, count, value)
    }
    Alpha(value) => {
      check_threshold(value)
      Array::makei(count, fn(i) { pixels[i * 4 + 3].to_int() >= value })
    }
    Otsu => luma_mask(pixels, count, otsu_cut(pixels, count))
    Adaptive(radius, bias) => adaptive_mask(pixels, width, height, radius, bias)
  }
  { width, height, pixels: foreground, }
}
