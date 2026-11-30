///|
test "column-major counts and initial background run" {
  let mask : @trace.Mask = {
    width: 3,
    height: 2,
    pixels: [true, false, true, false, true, false],
  }
  let plain = "{\"size\":[2,3],\"counts\":[0,1,2,2,1]}"
  let packed = "{\"size\":[2,3],\"counts\":\"0121O\"}"
  assert_eq(@coco.encode(mask), plain)
  assert_eq(@coco.encode(mask, compressed=true), packed)
  for document in [plain, packed] {
    let decoded = @coco.decode(document)
    assert_eq((decoded.width, decoded.height), (3, 2))
    assert_eq(decoded.pixels, mask.pixels)
  }
}

///|
test "COCO signed delta fixture spans columns and uses multiple digits" {
  // Reference counts [0,40,7,2,20,3], in six alternating column-major runs.
  // The first foreground run fills columns 0..4; the remaining runs exercise
  // a negative two-character delta (-38) and a positive delta (+13).
  // Verified with pycocotools 2.0.11, using mask.encode() on the rows below
  // as a Fortran-contiguous uint8 NumPy array.
  let mask = @coco.decode("{\"size\":[8,9],\"counts\":\"0X17jN=1\"}")
  let rows = [
    "#####.#..", "#####....", "#####....", "#####....", "#####....", "#####...#",
    "#####...#", "######..#",
  ]
  assert_eq((mask.width, mask.height), (9, 8))
  for y, row in rows {
    for x, pixel in row {
      assert_eq(mask.pixels[y * mask.width + x], pixel == '#')
    }
  }
  assert_eq(@coco.encode(mask), "{\"size\":[8,9],\"counts\":[0,40,7,2,20,3]}")
  assert_eq(
    @coco.encode(mask, compressed=true),
    "{\"size\":[8,9],\"counts\":\"0X17jN=1\"}",
  )
}

///|
test "backslashes in compressed counts are escaped as JSON" {
  let mask : @trace.Mask = {
    width: 11,
    height: 4,
    pixels: Array::make(44, false),
  }
  let encoded = "{\"size\":[4,11],\"counts\":\"\\\\1\"}"
  assert_eq(@coco.encode(mask, compressed=true), encoded)
  assert_eq(@coco.decode(encoded).pixels, mask.pixels)
}

///|
test "both COCO JSON forms round-trip all small masks" {
  for pattern in 0..<512 {
    let mask : @trace.Mask = {
      width: 3,
      height: 3,
      pixels: Array::makei(9, fn(i) { (pattern & (1 << i)) != 0 }),
    }
    for compressed in [false, true] {
      let decoded = @coco.decode(@coco.encode(mask, compressed~))
      assert_eq(decoded.pixels, mask.pixels)
    }
  }
}

///|
test "invalid counts, malformed documents, and excessive mask sizes are rejected" {
  for
    input in [
      "", "[]", "{\"size\":[1,2]}", "{\"size\":[0,2],\"counts\":[0]}", "{\"size\":[1.5,2],\"counts\":[3]}",
      "{\"size\":[-1,2],\"counts\":[1]}", "{\"size\":[1,2,3],\"counts\":[2]}", "{\"size\":[1,2],\"counts\":[1]}",
      "{\"size\":[1,2],\"counts\":[3]}", "{\"size\":[1,2],\"counts\":[-1,3]}", "{\"size\":[1,2],\"counts\":[0.5,1.5]}",
      "{\"size\":[1,2],\"counts\":[true,1]}", "{\"size\":[1,2],\"counts\":[2147483648]}",
      "{\"size\":[1,2],\"counts\":[]}", "{\"size\":[1,2],\"counts\":\"\"}", "{\"size\":[1,2],\"counts\":\"P\"}",
      "{\"size\":[1,2],\"counts\":\"p\"}", "{\"size\":[1,2],\"counts\":\"O\"}", "{\"size\":[1,2],\"counts\":\"PPPPPPP0\"}",
      "{\"size\":[1,2],\"counts\":\"3\"}", "{\"size\":[1,2],\"counts\":\"1\"}", "{\"size\":[50000,50000],\"counts\":[1]}",
      "{\"size\":[1,16777217],\"counts\":[16777217]}",
    ] {
    let rejected = try {
      ignore(@coco.decode(input))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  let input = "{\"size\":[2,2],\"counts\":[4]}"
  let rejected = try {
    ignore(@coco.decode(input, max_pixels=3))
    false
  } catch {
    _ => true
  }
  assert_true(rejected)
  assert_eq(@coco.decode(input, max_pixels=4).pixels, [
    false, false, false, false,
  ])
}

///|
test "encode rejects inconsistent masks and decode accepts zero runs" {
  for
    mask in [
      @trace.Mask::{ width: 0, height: 1, pixels: [], },
      @trace.Mask::{ width: 2, height: 2, pixels: [true], },
    ] {
    let rejected = try {
      ignore(@coco.encode(mask))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  let mask = @coco.decode("{\"size\":[1,2],\"counts\":[0,1,0,1,0]}")
  assert_eq(mask.pixels, [true, true])
}
