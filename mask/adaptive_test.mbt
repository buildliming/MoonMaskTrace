///|
test "adaptive thresholds preserve both light and dark strokes without rounding" {
  // The visible neighborhoods are isolated by a transparent pixel. Their
  // means are 101.5 and 201, so a bias of 1 picks only the first dark pixel.
  let rgba = b"\x64\x64\x64\xff\x67\x67\x67\xff\x00\x00\x00\x00\xc8\xc8\xc8\xff\xca\xca\xca\xff"
  assert_eq(@mask.from_rgba(5, 1, rgba, Adaptive(1, 1)).pixels, [
    true, false, false, false, false,
  ])
  assert_eq(@mask.from_rgba(5, 1, rgba, Adaptive(1, 0)).pixels, [
    true, false, false, true, false,
  ])
}

///|
test "adaptive rectangle sums agree with a direct visible-pixel reference" {
  let width = 5
  let height = 4
  let lumas = [
    11, 5, 20, 218, 198, 13, 3, 19, 223, 200, 23, 4, 99, 94, 250, 41, 111, 17, 7,
    250,
  ]
  let alphas = [
    0, 255, 255, 255, 255, 255, 1, 0, 255, 0, 255, 128, 255, 1, 255, 0, 255, 0, 255,
    255,
  ]
  let rgba = Bytes::makei(width * height * 4, fn(i) {
    let sample = i / 4
    if i % 4 == 3 {
      alphas[sample].to_byte()
    } else {
      lumas[sample].to_byte()
    }
  })
  for radius in [1, 2, 2147483647] {
    for bias in [0, 2, 8, 255] {
      let expected = Array::makei(width * height, fn(i) {
        let mut sum = 0
        let mut visible = 0
        for j in 0..<(width * height) {
          let dx = j % width - i % width
          let dy = j / width - i / width
          if dx.abs() <= radius && dy.abs() <= radius && alphas[j] != 0 {
            sum += lumas[j]
            visible += 1
          }
        }
        alphas[i] != 0 && (lumas[i] + bias) * visible < sum
      })
      assert_eq(
        @mask.from_rgba(width, height, rgba, Adaptive(radius, bias)).pixels,
        expected,
      )
    }
  }
}

///|
test "adaptive validation rejects invalid parameters and oversized tables" {
  for settings in [(0, 8), (-1, 8), (1, -1), (1, 256)] {
    let (radius, bias) = settings
    let rejected = try {
      ignore(@mask.from_rgba(1, 1, b"\xff\xff\xff\xff", Adaptive(radius, bias)))
      false
    } catch {
      @mask.InvalidAdaptiveParameters(actual_radius, actual_bias) =>
        actual_radius == radius && actual_bias == bias
      _ => false
    }
    assert_true(rejected)
  }
  let oversized = try {
    ignore(@mask.from_rgba(12000001, 1, b"", Adaptive(1, 8)))
    false
  } catch {
    @mask.AdaptiveImageTooLarge(12000001, 12000000) => true
    _ => false
  }
  assert_true(oversized)
}
