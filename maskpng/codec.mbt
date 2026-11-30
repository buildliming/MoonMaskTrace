///|
pub(all) suberror PngMaskError {
  InvalidPngDimensions(Int32, Int32)
  InvalidPngPixelCount(Int32, Int32)
  InvalidGrayPixel(Int32)
  InvalidLabel(Int32, Int32)
  PngOutputTooLarge
}

///|
/// A categorical mask, where pixel values are the decoded gray samples.
pub(all) struct GrayLabels {
  width : Int32
  height : Int32
  pixels : Array[Int32]
}

///|
/// Decode opaque PNG pixels into 8-bit grayscale category IDs. Packed gray
/// samples expand to the 0..255 range, and indexed pixels use their palette
/// colors. RGB pixels must have equal channels. Sixteen-bit PNGs are rejected
/// because the image decoder would discard the low byte of each sample.
pub fn decode_labels(data : Bytes) -> GrayLabels raise {
  // The bit depth follows the width and height in the first IHDR chunk.
  if data.length() >= 33 &&
    data.has_prefix(b"\x89PNG\x0D\x0A\x1A\x0A\x00\x00\x00\x0DIHDR"[:]) &&
    data[24] == b'\x10' {
    raise Failure::Failure("16-bit PNG samples are unsupported for label masks")
  }
  let image = @image.decode_png(data)
  let count = image.width * image.height
  let source = image.data
  let pixels = match image.format {
    @image.Gray8 => Array::makei(count, fn(index) { source[index].to_int() })
    format => {
      let (stride, color, alpha) = match format {
        @image.GrayA8 => (2, false, true)
        @image.RGB8 => (3, true, false)
        @image.RGBA8 => (4, true, true)
        @image.Gray8 => (1, false, false)
      }
      Array::makei(count, fn(index) raise {
        let offset = index * stride
        let gray = source[offset]
        if (color && (source[offset + 1] != gray || source[offset + 2] != gray)) ||
          (alpha && source[offset + stride - 1] != b'\xFF') {
          raise InvalidGrayPixel(index)
        }
        gray.to_int()
      })
    }
  }
  { width: image.width, height: image.height, pixels, }
}

///|
fn validate_dimensions(
  width : Int32,
  height : Int32,
  length : Int32,
) -> Unit raise PngMaskError {
  let count = width.to_int64() * height.to_int64()
  if width <= 0 || height <= 0 || count > 2147483647L {
    raise InvalidPngDimensions(width, height)
  }
  if length != count.to_int() {
    raise InvalidPngPixelCount(count.to_int(), length)
  }
}

///|
/// Encode a binary mask as a 1-bit grayscale PNG, with a black foreground.
pub fn encode_binary(mask : @trace.Mask) -> Bytes raise PngMaskError {
  let { width, height, pixels, } = mask
  validate_dimensions(width, height, pixels.length())
  let bytes_per_row = (width - 1) / 8 + 1
  let writer = StoredPngWriter::start(width, height, b'\x01', bytes_per_row)
  for y in 0..<height {
    writer.write_sample(b'\x00')
    let row = y * width
    let mut sample = 0
    for x in 0..<width {
      if !pixels[row + x] {
        sample = sample | (1 << (7 - x % 8))
      }
      if x % 8 == 7 || x == width - 1 {
        writer.write_sample(sample.to_byte())
        sample = 0
      }
    }
  }
  writer.finish()
}

///|
/// Encode category IDs as their exact 8-bit grayscale values.
pub fn encode_labels(
  width : Int32,
  height : Int32,
  pixels : Array[Int32],
) -> Bytes raise PngMaskError {
  validate_dimensions(width, height, pixels.length())
  let writer = StoredPngWriter::start(width, height, b'\x08', width)
  for y in 0..<height {
    writer.write_sample(b'\x00')
    for x in 0..<width {
      let index = y * width + x
      let label = pixels[index]
      if label < 0 || label > 255 {
        raise InvalidLabel(index, label)
      }
      writer.write_sample(label.to_byte())
    }
  }
  writer.finish()
}

///|
priv struct StoredPngWriter {
  output : @buffer.Buffer
  mut remaining : Int32
  mut block_remaining : Int32
  mut crc : UInt32
  mut adler_a : UInt32
  mut adler_b : UInt32
  mut adler_pending : Int32
}

///|
fn StoredPngWriter::start(
  width : Int32,
  height : Int32,
  depth : Byte,
  bytes_per_row : Int32,
) -> StoredPngWriter raise PngMaskError {
  let size = height.to_int64() * (bytes_per_row.to_int64() + 1L)
  let compressed = size + (size + 65534L) / 65535L * 5L + 6L
  if compressed + 57L > 2147483647L {
    raise PngOutputTooLarge
  }
  let ihdr = @buffer.Buffer(capacity=13)
  ihdr.write_int_be(width)
  ihdr.write_int_be(height)
  ihdr.write_byte(depth)
  ihdr.write_bytesview(b"\x00\x00\x00\x00"[:])
  let output = @buffer.Buffer(capacity=compressed.to_int() + 57)
  output.write_bytesview(b"\x89PNG\x0D\x0A\x1A\x0A"[:])
  write_chunk(output, b"IHDR", ihdr.to_bytes())
  output.write_int_be(compressed.to_int())
  output.write_bytesview(b"IDAT"[:])
  let writer = {
    output,
    remaining: size.to_int(),
    block_remaining: 0,
    crc: update_crc(0xFFFFFFFFU, b"IDAT"),
    adler_a: 1U,
    adler_b: 0U,
    adler_pending: 0,
  }
  writer.write_idat(b'\x78')
  writer.write_idat(b'\x01')
  writer
}

///|
fn StoredPngWriter::write_idat(self : StoredPngWriter, byte : Byte) -> Unit {
  self.output.write_byte(byte)
  self.crc = crc_byte(self.crc, byte)
}

///|
/// Writes the uncompressed scanline bytes directly into the output IDAT.
/// This avoids retaining separate scanline and compressed buffers.
fn StoredPngWriter::write_sample(self : StoredPngWriter, byte : Byte) -> Unit {
  if self.block_remaining == 0 {
    let length = self.remaining.min(65535)
    let complement = 65535 - length
    self.write_idat(if length == self.remaining { b'\x01' } else { b'\x00' })
    self.write_idat(length.to_byte())
    self.write_idat((length >> 8).to_byte())
    self.write_idat(complement.to_byte())
    self.write_idat((complement >> 8).to_byte())
    self.block_remaining = length
  }
  self.write_idat(byte)
  self.block_remaining -= 1
  self.remaining -= 1
  self.adler_a += byte.to_uint()
  self.adler_b += self.adler_a
  self.adler_pending += 1
  // With 4096 bytes between reductions, both accumulators fit in UInt.
  if self.adler_pending == 4096 {
    self.adler_a %= 65521U
    self.adler_b %= 65521U
    self.adler_pending = 0
  }
}

///|
fn StoredPngWriter::finish(self : StoredPngWriter) -> Bytes {
  let adler = ((self.adler_b % 65521U) << 16) | (self.adler_a % 65521U)
  for shift in [24, 16, 8, 0] {
    self.write_idat((adler >> shift).to_byte())
  }
  self.output.write_uint_be(self.crc ^ 0xFFFFFFFFU)
  write_chunk(self.output, b"IEND", b"")
  self.output.to_bytes()
}

///|
let crc_table : FixedArray[UInt32] = FixedArray::makei(256, fn(index) {
  let mut crc = index.reinterpret_as_uint()
  for _ in 0..<8 {
    crc = if (crc & 1U) != 0U { (crc >> 1) ^ 0xEDB88320U } else { crc >> 1 }
  }
  crc
})

///|
fn update_crc(initial : UInt32, payload : Bytes) -> UInt32 {
  let mut crc = initial
  for byte in payload {
    crc = crc_byte(crc, byte)
  }
  crc
}

///|
fn crc_byte(crc : UInt32, byte : Byte) -> UInt32 {
  (crc >> 8) ^ crc_table[((crc ^ byte.to_uint()) & 255U).reinterpret_as_int()]
}

///|
fn write_chunk(output : @buffer.Buffer, kind : Bytes, data : Bytes) -> Unit {
  output.write_int_be(data.length())
  output.write_bytesview(kind[:])
  output.write_bytesview(data[:])
  let crc = update_crc(update_crc(0xFFFFFFFFU, kind), data)
  output.write_uint_be(crc ^ 0xFFFFFFFFU)
}
