///|
test "component bounds, perimeter, and discovery order include holes and diagonal contacts" {
  let source = mask_from_rows([
    "###....##", "#.#....##", "###......", "...#.....", "....#....",
  ])
  let original = source.pixels.copy()
  let records = @mask.components(source).map(fn(item) {
    (item.area, item.left, item.top, item.right, item.bottom, item.perimeter)
  })
  assert_eq(records, [
    (8, 0, 0, 3, 3, 16L),
    (4, 7, 0, 9, 2, 8L),
    (1, 3, 3, 4, 4, 4L),
    (1, 4, 4, 5, 5, 4L),
  ])
  assert_eq(source.pixels, original)
}

///|
test "component analysis handles empty foreground and rejects malformed masks" {
  assert_true(@mask.components(mask_from_rows(["...."])).is_empty())
  let rejected = try {
    ignore(@mask.components({ width: 2, height: 1, pixels: [true], }))
    false
  } catch {
    @mask.InvalidMaskLength(2, 1) => true
    _ => false
  }
  assert_true(rejected)
}
