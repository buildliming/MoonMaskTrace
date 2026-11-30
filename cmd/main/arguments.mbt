///|
let usage : String =
  #|Usage: moon run --target js cmd/main -- <command> ...
  #|  trace input.png output.svg [mask options] [--verify]
  #|  export input.png output.json [mask options] [--verify]
  #|  labels input.png output [--format svg|json] [--background 0..255] [--verify]
  #|  rasterize input.json output.png
  #|  crop input.json output.png X Y WIDTH HEIGHT
  #|  svg-import input.svg output.png [--background 0..255]
  #|  transform input.json output.json flip-x|flip-y|rotate90|rotate180|rotate270
  #|  coco-export input.png mask.json [mask options] [--compressed] [--verify]
  #|  coco-import mask.json output.png
  #|  inspect input.png [mask options] [--components]
  #|  compare expected.png actual.png [mask options]
  #|  compare-labels expected.png actual.png
  #|Mask options: --mode luma|alpha|otsu|adaptive --threshold 0..255 --invert
  #|              --radius N --bias 0..255 (adaptive only)
  #|              --min-component-area N --max-hole-area N
  #|Omit 'trace' for the original input.png output.svg syntax.

///|
priv enum Command {
  Help
  Trace(String, String, MaskOptions)
  Export(String, String, MaskOptions)
  Labels(String, String, LabelOptions)
  Rasterize(String, String)
  Crop(String, String, @raster.Window)
  SvgImport(String, String, Int32?)
  Transform(String, String, @geometry.Transform)
  CocoExport(String, String, MaskOptions)
  CocoImport(String, String)
  Inspect(String, MaskOptions)
  Compare(String, String, MaskOptions)
  CompareLabels(String, String)
}

///|
priv struct MaskOptions {
  threshold : @mask.Threshold
  invert : Bool
  min_component_area : Int32
  max_hole_area : Int32
  verify : Bool
  show_components : Bool
  compressed : Bool
}

///|
priv struct LabelOptions {
  background : Int32
  json : Bool
  verify : Bool
}

///|
suberror CommandError {
  InvalidArguments(String)
  FileError(String)
  VerificationError(Int32)
  CanvasTooLarge(Int32, Int32)
}

///|
fn value_arg(
  args : ArrayView[String],
  index : Int32,
) -> String raise CommandError {
  guard index + 1 < args.length() else {
    raise InvalidArguments("Expected a value for \{args[index]}.")
  }
  args[index + 1]
}

///|
fn integer_arg(
  value : String,
  option : String,
  max~ : Int32,
) -> Int32 raise CommandError {
  let number = @string.parse_int(value, radix=10) catch {
    _ =>
      raise InvalidArguments("\{option} must be an integer from 0 to \{max}.")
  }
  if number < 0 || number > max {
    raise InvalidArguments("\{option} must be an integer from 0 to \{max}.")
  }
  number
}

///|
fn parse_mask_options(
  args : ArrayView[String],
  allow_verify~ : Bool = false,
  allow_components~ : Bool = false,
  allow_compressed~ : Bool = false,
) -> MaskOptions raise CommandError {
  let mut mode = "luma"
  let mut threshold = None
  let mut radius = None
  let mut bias = None
  let mut invert = false
  let mut verify = false
  let mut show_components = false
  let mut compressed = false
  let mut min_component_area = 1
  let mut max_hole_area = 0
  for index = 0; index < args.length(); {
    let option = args[index]
    match option {
      "--invert" => {
        invert = true
        continue index + 1
      }
      "--verify" if allow_verify => {
        verify = true
        continue index + 1
      }
      "--components" if allow_components => {
        show_components = true
        continue index + 1
      }
      "--compressed" if allow_compressed => {
        compressed = true
        continue index + 1
      }
      "--mode" => {
        mode = value_arg(args, index)
        match mode {
          "luma" | "alpha" | "otsu" | "adaptive" => ()
          _ =>
            raise InvalidArguments(
              "Expected --mode luma, alpha, otsu or adaptive.",
            )
        }
      }
      "--threshold" =>
        threshold = Some(integer_arg(value_arg(args, index), option, max=255))
      "--radius" => {
        let value = integer_arg(value_arg(args, index), option, max=2147483647)
        if value == 0 {
          raise InvalidArguments("--radius must be at least 1.")
        }
        radius = Some(value)
      }
      "--bias" =>
        bias = Some(integer_arg(value_arg(args, index), option, max=255))
      "--min-component-area" =>
        min_component_area = integer_arg(
          value_arg(args, index),
          option,
          max=2147483647,
        )
      "--max-hole-area" =>
        max_hole_area = integer_arg(
          value_arg(args, index),
          option,
          max=2147483647,
        )
      _ => raise InvalidArguments("Unknown option \{option}.")
    }
    continue index + 2
  }
  if mode != "adaptive" && (radius is Some(_) || bias is Some(_)) {
    raise InvalidArguments("--radius and --bias require --mode adaptive.")
  }
  let threshold : @mask.Threshold = match (mode, threshold) {
    ("luma", n) => @mask.Luma(n.unwrap_or(128))
    ("alpha", n) => @mask.Alpha(n.unwrap_or(128))
    ("otsu", None) => @mask.Otsu
    ("adaptive", None) =>
      @mask.Adaptive(radius.unwrap_or(15), bias.unwrap_or(8))
    _ => raise InvalidArguments("--threshold requires --mode luma or alpha.")
  }
  {
    threshold,
    invert,
    min_component_area,
    max_hole_area,
    verify,
    show_components,
    compressed,
  }
}

///|
fn parse_label_options(
  args : ArrayView[String],
) -> LabelOptions raise CommandError {
  let mut background = 0
  let mut json = false
  let mut verify = false
  for index = 0; index < args.length(); {
    let option = args[index]
    match option {
      "--verify" => {
        verify = true
        continue index + 1
      }
      "--background" =>
        background = integer_arg(value_arg(args, index), option, max=255)
      "--format" =>
        json = match value_arg(args, index) {
          "svg" => false
          "json" => true
          _ => raise InvalidArguments("Expected --format svg or json.")
        }
      _ => raise InvalidArguments("Unknown option \{option}.")
    }
    continue index + 2
  }
  { background, json, verify, }
}

///|
fn parse_command(args : ArrayView[String]) -> Command raise CommandError {
  match args {
    ["--help"] | ["-h"] | ["help"] => Help
    ["trace", input, output, .. options] =>
      Trace(input, output, parse_mask_options(options, allow_verify=true))
    ["export", input, output, .. options] =>
      Export(input, output, parse_mask_options(options, allow_verify=true))
    ["labels", input, output, .. options] =>
      Labels(input, output, parse_label_options(options))
    ["rasterize", input, output] => Rasterize(input, output)
    ["crop", input, output, x, y, width, height] =>
      Crop(input, output, parse_window(x, y, width, height))
    ["svg-import", input, output] => SvgImport(input, output, None)
    ["svg-import", input, output, "--background", background] =>
      SvgImport(
        input,
        output,
        Some(integer_arg(background, "--background", max=255)),
      )
    ["transform", input, output, operation] =>
      Transform(input, output, parse_transform(operation))
    ["coco-export", input, output, .. options] =>
      CocoExport(
        input,
        output,
        parse_mask_options(options, allow_verify=true, allow_compressed=true),
      )
    ["coco-import", input, output] => CocoImport(input, output)
    ["inspect", input, .. options] =>
      Inspect(input, parse_mask_options(options, allow_components=true))
    ["compare", expected, actual, .. options] =>
      Compare(expected, actual, parse_mask_options(options))
    ["compare-labels", expected, actual] => CompareLabels(expected, actual)
    [
      "trace"
      | "export"
      | "labels"
      | "rasterize"
      | "crop"
      | "svg-import"
      | "transform"
      | "coco-export"
      | "coco-import"
      | "inspect"
      | "compare"
      | "compare-labels",
      ..,
    ] => raise InvalidArguments("Wrong number of arguments for \{args[0]}.")
    [input, output, .. options] if !input.has_prefix("-") =>
      Trace(input, output, parse_mask_options(options, allow_verify=true))
    _ =>
      raise InvalidArguments(
        "Expected a command or an input PNG and output SVG path.",
      )
  }
}

///|
fn parse_window(
  x : String,
  y : String,
  width : String,
  height : String,
) -> @raster.Window raise CommandError {
  let x = integer_arg(x, "X", max=2147483647)
  let y = integer_arg(y, "Y", max=2147483647)
  let width = integer_arg(width, "WIDTH", max=2147483647)
  let height = integer_arg(height, "HEIGHT", max=2147483647)
  if width == 0 || height == 0 {
    raise InvalidArguments("Crop width and height must be positive.")
  }
  { x, y, width, height, }
}

///|
fn parse_transform(
  operation : String,
) -> @geometry.Transform raise CommandError {
  match operation {
    "flip-x" => @geometry.FlipX
    "flip-y" => @geometry.FlipY
    "rotate90" => @geometry.Rotate90
    "rotate180" => @geometry.Rotate180
    "rotate270" => @geometry.Rotate270
    _ => raise InvalidArguments("Unknown transform \{operation}.")
  }
}
