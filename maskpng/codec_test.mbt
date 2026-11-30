///|
test "binary PNG packs rows independently at non-byte widths" {
  let pixels = Array::makei(27, fn(i) { i % 4 == 0 || i == 26 })
  let png = @maskpng.encode_binary({ width: 9, height: 3, pixels, })
  assert_eq(png[24], b'\x01')
  let result = @maskpng.decode_labels(png)
  assert_eq(result.width, 9)
  assert_eq(result.height, 3)
  assert_eq(
    result.pixels,
    pixels.map(fn(filled) { if filled { 0 } else { 255 } }),
  )
}

///|
test "packed grayscale PNG labels expand to the same 8-bit levels as before" {
  // One row of 2-bit samples 0, 1, 2, 3 and 4-bit samples 0, 5, 10, 15.
  let two_bit = b"\x89PNG\x0D\x0A\x1A\x0A\x00\x00\x00\x0DIHDR\x00\x00\x00\x04\x00\x00\x00\x01\x02\x00\x00\x00\x00\x96\xe7\x48\xb0\x00\x00\x00\x0aIDAT\x78\x9c\x63\x90\x06\x00\x00\x1d\x00\x1c\x8e\xf4\xf5\x21\x00\x00\x00\x00IEND\xae\x42\x60\x82"
  let four_bit = b"\x89PNG\x0D\x0A\x1A\x0A\x00\x00\x00\x0DIHDR\x00\x00\x00\x04\x00\x00\x00\x01\x04\x00\x00\x00\x00\x19\xa7\xbd\x10\x00\x00\x00\x0bIDAT\x78\x9c\x63\x60\x5d\x0f\x00\x00\xbc\x00\xb5\x82\x41\x82\x9c\x00\x00\x00\x00IEND\xae\x42\x60\x82"
  for png in [two_bit, four_bit] {
    let labels = @maskpng.decode_labels(png)
    assert_eq((labels.width, labels.height), (4, 1))
    assert_eq(labels.pixels, [0, 85, 170, 255])
  }
}

///|
test "16-bit label PNGs are rejected before losing sample precision" {
  // Two gray samples (1, 2) and an RGBA pixel (0x1101, 0x1102, 0x1103, 0xfffe).
  let gray = b"\x89PNG\x0D\x0A\x1A\x0A\x00\x00\x00\x0DIHDR\x00\x00\x00\x02\x00\x00\x00\x01\x10\x00\x00\x00\x00\x81\xd9\xfc\x15\x00\x00\x00\x0dIDAT\x78\x9c\x63\x60\x60\x64\x60\x02\x00\x00\x0a\x00\x04\x17\x42\x59\x03\x00\x00\x00\x00IEND\xae\x42\x60\x82"
  let rgba = b"\x89PNG\x0D\x0A\x1A\x0A\x00\x00\x00\x0DIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x10\x06\x00\x00\x00\x4f\x85\x18\xca\x00\x00\x00\x11IDAT\x78\x9c\x63\x10\x64\x14\x64\x12\x64\xfe\xff\x0f\x00\x04\x51\x02\x37\x39\x82\xa4\x26\x00\x00\x00\x00IEND\xae\x42\x60\x82"
  for png in [gray, rgba] {
    let rejected = try {
      ignore(@maskpng.decode_labels(png))
      false
    } catch {
      Failure::Failure("16-bit PNG samples are unsupported for label masks") =>
        true
      _ => false
    }
    assert_true(rejected)
  }
}

///|
test "gray PNG preserves each label over multiple DEFLATE blocks" {
  let pixels = Array::makei(401 * 164, fn(i) { (i * 11 + i / 401) % 256 })
  let png = @maskpng.encode_labels(401, 164, pixels)
  assert_eq(png[24], b'\x08')
  let result = @maskpng.decode_labels(png)
  assert_eq(result.width, 401)
  assert_eq(result.height, 164)
  assert_eq(result.pixels, pixels)
}

///|
test "gray PNG rejects invalid dimensions, pixel counts and category IDs" {
  let rejected_dimensions = try {
    ignore(@maskpng.encode_labels(2147483647, 2, []))
    false
  } catch {
    @maskpng.InvalidPngDimensions(_, _) => true
    _ => false
  }
  let rejected_count = try {
    ignore(@maskpng.encode_labels(2, 2, [0]))
    false
  } catch {
    @maskpng.InvalidPngPixelCount(4, 1) => true
    _ => false
  }
  let rejected_sample = try {
    ignore(@maskpng.encode_labels(2, 1, [0, 256]))
    false
  } catch {
    @maskpng.InvalidLabel(1, 256) => true
    _ => false
  }
  assert_true(rejected_dimensions && rejected_count && rejected_sample)
}
