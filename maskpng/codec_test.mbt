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
