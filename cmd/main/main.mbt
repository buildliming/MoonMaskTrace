///|
fn read_mask(input : String, options : MaskOptions) -> @trace.Mask raise {
  let image = @image.decode_png(read_file(input)).to_rgba8()
  let mask = @mask.from_rgba(
    image.width,
    image.height,
    image.data,
    options.threshold,
  )
  if !options.invert &&
    options.min_component_area <= 1 &&
    options.max_hole_area == 0 {
    return mask
  }
  @mask.clean(
    mask,
    invert=options.invert,
    min_component_area=options.min_component_area,
    max_hole_area=options.max_hole_area,
  )
}

///|
fn binary_rings(document : @geometry.Document) -> Array[@trace.Ring] {
  match document.layers {
    [layer] => layer.rings
    _ => []
  }
}

///|
fn check_geometry_canvas(
  width : Int32,
  height : Int32,
) -> Unit raise CommandError {
  // The geometry file can specify dimensions without including any pixels.
  if width.to_int64() * height.to_int64() > 16777216L {
    raise CanvasTooLarge(width, height)
  }
}

///|
fn binary_vector(
  input : String,
  output : String,
  options : MaskOptions,
  json~ : Bool,
) -> Unit raise {
  let mask = read_mask(input, options)
  if json {
    check_geometry_canvas(mask.width, mask.height)
  }
  let document = @geometry.from_mask(mask)
  let rings = binary_rings(document)
  if options.verify {
    let restored = @raster.rasterize(document.width, document.height, rings)
    let difference = @raster.compare(mask, restored).different_pixels()
    if difference != 0 {
      raise VerificationError(difference)
    }
  }
  let contents = if json {
    @geometry.encode(document) + "\n"
  } else {
    @trace.to_svg(document.width, document.height, rings)
  }
  write_file(input, output, @utf8.encode(contents[:]))
}

///|
fn label_vector(
  input : String,
  output : String,
  options : LabelOptions,
) -> Unit raise {
  let { width, height, pixels, } = @maskpng.decode_labels(read_file(input))
  if options.json {
    check_geometry_canvas(width, height)
  }
  let document = @geometry.from_labels(
    width,
    height,
    pixels,
    background=options.background,
  )
  if options.verify {
    let restored = @raster.rasterize_labels(
      width,
      height,
      document.layers,
      background=document.background,
    )
    let mut difference = 0
    for index, value in pixels {
      if value != restored[index] {
        difference += 1
      }
    }
    if difference != 0 {
      raise VerificationError(difference)
    }
  }
  let contents = if options.json {
    @geometry.encode(document) + "\n"
  } else {
    @trace.labels_to_svg(
      width,
      height,
      document.layers,
      background=document.background,
    )
  }
  write_file(input, output, @utf8.encode(contents[:]))
}

///|
fn restore_png(input : String, output : String) -> Unit raise {
  write_file(input, output, encode_geometry_png(read_geometry(input)))
}

///|
fn encode_geometry_png(document : @geometry.Document) -> Bytes raise {
  let { width, height, background, layers, kind, } = document
  check_geometry_canvas(width, height)
  match kind {
    @geometry.Binary =>
      @maskpng.encode_binary(
        @raster.rasterize(width, height, binary_rings(document)),
      )
    @geometry.Labels => {
      let pixels = @raster.rasterize_labels(width, height, layers, background~)
      @maskpng.encode_labels(width, height, pixels)
    }
  }
}

///|
fn crop_geometry(
  input : String,
  output : String,
  window : @raster.Window,
) -> Unit raise {
  let document = read_geometry(input)
  let { width, height, background, layers, kind, } = document
  check_geometry_canvas(window.width, window.height)
  let encoded = match kind {
    @geometry.Binary =>
      @maskpng.encode_binary(
        @raster.rasterize_window(width, height, binary_rings(document), window),
      )
    @geometry.Labels => {
      let pixels = @raster.rasterize_labels_window(
        width,
        height,
        layers,
        window,
        background~,
      )
      @maskpng.encode_labels(window.width, window.height, pixels)
    }
  }
  write_file(input, output, encoded)
}

///|
fn import_svg(
  input : String,
  output : String,
  background : Int32?,
) -> Unit raise {
  let text = @utf8.decode(read_file(input)[:])
  let document = @svgmask.decode(text[:], background?)
  write_file(input, output, encode_geometry_png(document))
}

///|
fn read_geometry(input : String) -> @geometry.Document raise {
  let text = @utf8.decode(read_file(input)[:])
  @geometry.decode(text[:])
}

///|
fn transform_geometry(
  input : String,
  output : String,
  operation : @geometry.Transform,
) -> Unit raise {
  let document = @geometry.transform(read_geometry(input), operation)
  let contents = @geometry.encode(document) + "\n"
  write_file(input, output, @utf8.encode(contents[:]))
}

///|
fn export_coco(
  input : String,
  output : String,
  options : MaskOptions,
) -> Unit raise {
  let mask = read_mask(input, options)
  check_geometry_canvas(mask.width, mask.height)
  let document = @coco.encode(mask, compressed=options.compressed)
  if options.verify {
    let restored = @coco.decode(document[:])
    let difference = @raster.compare(mask, restored).different_pixels()
    if difference != 0 {
      raise VerificationError(difference)
    }
  }
  let contents = document + "\n"
  write_file(input, output, @utf8.encode(contents[:]))
}

///|
fn import_coco(input : String, output : String) -> Unit raise {
  let text = @utf8.decode(read_file(input)[:])
  let mask = @coco.decode(text[:])
  write_file(input, output, @maskpng.encode_binary(mask))
}

///|
fn inspect_mask(input : String, options : MaskOptions) -> Unit raise {
  let mask = read_mask(input, options)
  let rings = @trace.trace(mask)
  let mut foreground = 0
  let mut holes = 0
  let mut vertices = 0
  for filled in mask.pixels {
    if filled {
      foreground += 1
    }
  }
  for ring in rings {
    if ring.is_hole {
      holes += 1
    }
    vertices += ring.points.length()
  }
  let details : Map[String, Json] = {
    "width": @json.to_json(mask.width),
    "height": @json.to_json(mask.height),
    "foreground_pixels": @json.to_json(foreground),
    "components": @json.to_json(rings.length() - holes),
    "holes": @json.to_json(holes),
    "vertices": @json.to_json(vertices),
  }
  if options.show_components {
    let regions = @mask.components(mask).map(region_json)
    details["regions"] = Json::array(regions)
  }
  println(Json::object(details).stringify())
}

///|
fn region_json(region : @mask.Component) -> Json {
  {
    "area": @json.to_json(region.area),
    "bounds": [
      @json.to_json(region.left),
      @json.to_json(region.top),
      @json.to_json(region.right),
      @json.to_json(region.bottom),
    ],
    "perimeter": @json.to_json(region.perimeter.to_double()),
  }
}

///|
fn compare_masks(
  expected : String,
  actual : String,
  options : MaskOptions,
) -> Unit raise {
  let left = read_mask(expected, options)
  let right = read_mask(actual, options)
  let metrics = @raster.compare(left, right)
  let report : Json = {
    "width": @json.to_json(left.width),
    "height": @json.to_json(left.height),
    "true_positive": @json.to_json(metrics.true_positive),
    "true_negative": @json.to_json(metrics.true_negative),
    "false_positive": @json.to_json(metrics.false_positive),
    "false_negative": @json.to_json(metrics.false_negative),
    "different_pixels": @json.to_json(metrics.different_pixels()),
    "iou": @json.to_json(metrics.iou()),
    "dice": @json.to_json(metrics.dice()),
  }
  println(report.stringify())
}

///|
fn category_json(category : @raster.CategoryComparison) -> Json {
  {
    "label": @json.to_json(category.label),
    "expected_pixels": @json.to_json(category.expected_pixels),
    "actual_pixels": @json.to_json(category.actual_pixels),
    "intersection_pixels": @json.to_json(category.intersection_pixels),
    "iou": @json.to_json(category.iou()),
    "dice": @json.to_json(category.dice()),
  }
}

///|
fn compare_label_files(expected : String, actual : String) -> Unit raise {
  let left = @maskpng.decode_labels(read_file(expected))
  let right = @maskpng.decode_labels(read_file(actual))
  if left.width != right.width || left.height != right.height {
    raise @raster.DimensionMismatch(
      left.width,
      left.height,
      right.width,
      right.height,
    )
  }
  let metrics = @raster.compare_labels(
    left.width,
    left.height,
    left.pixels,
    right.pixels,
  )
  let report : Json = {
    "width": @json.to_json(left.width),
    "height": @json.to_json(left.height),
    "matching_pixels": @json.to_json(metrics.matching_pixels),
    "different_pixels": @json.to_json(metrics.different_pixels),
    "categories": Json::array(metrics.categories.map(category_json)),
  }
  println(report.stringify())
}

///|
fn run(command : Command) -> Unit raise {
  match command {
    Help => println(usage)
    Trace(input, output, options) =>
      binary_vector(input, output, options, json=false)
    Export(input, output, options) =>
      binary_vector(input, output, options, json=true)
    Labels(input, output, options) => label_vector(input, output, options)
    Rasterize(input, output) => restore_png(input, output)
    Crop(input, output, window) => crop_geometry(input, output, window)
    SvgImport(input, output, background) =>
      import_svg(input, output, background)
    Transform(input, output, operation) =>
      transform_geometry(input, output, operation)
    CocoExport(input, output, options) => export_coco(input, output, options)
    CocoImport(input, output) => import_coco(input, output)
    Inspect(input, options) => inspect_mask(input, options)
    Compare(expected, actual, options) =>
      compare_masks(expected, actual, options)
    CompareLabels(expected, actual) => compare_label_files(expected, actual)
  }
}

///|
fn main {
  run(parse_command(@env.args()[2:])) catch {
    InvalidArguments(message) => report_error(message + "\n" + usage, 2)
    FileError(message) => report_error(message, 1)
    VerificationError(count) =>
      report_error("Round trip differs at \{count} pixels", 1)
    CanvasTooLarge(width, height) =>
      report_error(
        "Canvas \{width}x\{height} exceeds the 16777216-pixel PNG output limit",
        1,
      )
    error => report_error(error.to_string(), 1)
  }
}
