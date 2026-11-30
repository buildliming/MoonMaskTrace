///|
/// Errors from a malformed COCO RLE document or an invalid mask.
#derive(Debug)
pub(all) suberror CocoError {
  InvalidJson(String)
  InvalidSize(String)
  InvalidCounts(String)
  InvalidMask(String)
  PixelLimitExceeded(Int64, Int32)
}

///|
pub extend CocoError with Debug::{to_repr}

///|
fn nonnegative_integer(value : Json) -> Int32? {
  if value is Number(number, ..) && number >= 0.0 && number <= 2147483647.0 {
    let integer = number.to_int()
    if integer.to_double() == number {
      return Some(integer)
    }
  }
  None
}

///|
/// The COCO signed five-bit encoding is specified by the reference implementation:
/// https://github.com/cocodataset/cocoapi/blob/master/common/maskApi.c
fn unpack_runs(
  encoded : String,
  visit : (Int64) -> Unit raise CocoError,
) -> Unit raise CocoError {
  let mut bits = 0
  let mut number = 0L
  let mut previous = 0L
  let mut two_back = 0L
  let mut run_index = 0
  for symbol in encoded {
    let digit = symbol.to_int() - 48
    if digit < 0 || digit > 63 {
      raise InvalidCounts("compressed count character is outside ASCII 48..111")
    }
    number = number + ((digit & 31).to_int64() << bits)
    bits += 5
    if (digit & 32) != 0 {
      if bits == 35 {
        raise InvalidCounts("compressed count exceeds seven characters")
      }
      continue
    }
    if (digit & 16) != 0 {
      number -= 1L << bits
    }
    // The first three counts are absolute; each following one is a delta.
    let count = if run_index >= 3 { number + two_back } else { number }
    visit(count)
    two_back = previous
    previous = count
    run_index += 1
    number = 0L
    bits = 0
  }
  if bits != 0 {
    raise InvalidCounts("truncated compressed count")
  }
}

///|
fn walk_counts(
  value : Json,
  pixel_count : Int32,
  foreground_span : (Int32, Int32) -> Unit,
) -> Unit raise CocoError {
  let mut position = 0
  let mut foreground = false
  let apply = fn(count : Int64) raise CocoError {
    if count < 0L || count > (pixel_count - position).to_int64() {
      raise InvalidCounts(
        "run length is negative or exceeds the remaining pixels",
      )
    }
    let end = position + count.to_int()
    if foreground && position < end {
      foreground_span(position, end)
    }
    position = end
    foreground = !foreground
  }
  match value {
    Array(counts) =>
      for count in counts {
        guard nonnegative_integer(count) is Some(length) else {
          raise InvalidCounts(
            "uncompressed counts must be nonnegative integers",
          )
        }
        apply(length.to_int64())
      }
    String(encoded) => unpack_runs(encoded, apply)
    _ =>
      raise InvalidCounts("expected a run-length array or a compressed string")
  }
  if position != pixel_count {
    raise InvalidCounts("run lengths do not sum to the mask size")
  }
}

///|
/// Read one COCO RLE object. Its size is [height, width] and counts visit
/// pixels by column, starting with background. The returned mask is row-major.
/// The full run sequence is validated before allocating the mask.
pub fn decode(
  text : StringView,
  max_pixels~ : Int32 = 16777216,
) -> @trace.Mask raise CocoError {
  if max_pixels <= 0 {
    raise InvalidSize("max_pixels must be positive")
  }
  let document = @json.parse(text) catch {
    error => raise InvalidJson(error.to_string())
  }
  guard document is Object(fields) else {
    raise InvalidJson("expected one COCO RLE object")
  }
  guard fields.get("size") is Some(Array([height_json, width_json])) &&
    nonnegative_integer(height_json) is Some(height) &&
    nonnegative_integer(width_json) is Some(width) &&
    height > 0 &&
    width > 0 else {
    raise InvalidSize(
      "expected size [height, width] with positive integer dimensions",
    )
  }
  let area = height.to_int64() * width.to_int64()
  if area > max_pixels.to_int64() {
    raise PixelLimitExceeded(area, max_pixels)
  }
  guard fields.get("counts") is Some(counts) else {
    raise InvalidCounts("missing counts")
  }
  let pixel_count = area.to_int()
  walk_counts(counts, pixel_count, fn(_, _) { () })
  let pixels = Array::make(pixel_count, false)
  walk_counts(counts, pixel_count, fn(start, end) {
    let mut column = start / height
    let mut row = start % height
    let mut remaining = end - start
    while remaining > 0 {
      let length = remaining.min(height - row)
      let stop = row + length
      for y in row..<stop {
        pixels[y * width + column] = true
      }
      column += 1
      row = 0
      remaining -= length
    }
  })
  { width, height, pixels, }
}

///|
fn write_compressed_count(out : StringBuilder, value : Int64) -> Unit {
  let mut rest = value
  while true {
    let payload = (rest & 31L).to_int()
    rest = rest >> 5
    let last = if payload < 16 { rest == 0L } else { rest == -1L }
    let symbol = (payload + 48 + (if last { 0 } else { 32 })).unsafe_to_char()
    // A backslash is the only character in the COCO alphabet escaped in JSON.
    if symbol == '\\' {
      out.write_char('\\')
    }
    out.write_char(symbol)
    if last {
      break
    }
  }
}

///|
/// Write one COCO RLE object. JSON counts are an integer array by default.
/// Set compressed=true for the signed-delta string used by pycocotools.
pub fn encode(
  mask : @trace.Mask,
  compressed~ : Bool = false,
) -> String raise CocoError {
  let { width, height, pixels, } = mask
  let area = height.to_int64() * width.to_int64()
  if width <= 0 || height <= 0 || area > 2147483647L {
    raise InvalidSize(
      "mask dimensions must be positive with at most 2147483647 pixels",
    )
  }
  if pixels.length().to_int64() != area {
    raise InvalidMask("pixel count does not match the mask dimensions")
  }
  let out = StringBuilder()
  out.write_string("{\"size\":[\{height},\{width}],\"counts\":")
  out.write_char(if compressed { '"' } else { '[' })
  let mut run_index = 0
  let mut previous = 0
  let mut two_back = 0
  let write_count = fn(count : Int32) {
    if compressed {
      let delta = if run_index >= 3 { count - two_back } else { count }
      write_compressed_count(out, delta.to_int64())
      two_back = previous
      previous = count
    } else {
      if run_index != 0 {
        out.write_char(',')
      }
      out.write_string(count.to_string())
    }
    run_index += 1
  }
  let mut run = 0
  let mut foreground = false
  for x in 0..<width {
    for y in 0..<height {
      let pixel = pixels[y * width + x]
      if pixel == foreground {
        run += 1
      } else {
        write_count(run)
        foreground = pixel
        run = 1
      }
    }
  }
  write_count(run)
  out.write_char(if compressed { '"' } else { ']' })
  out.write_char('}')
  out.to_string()
}
