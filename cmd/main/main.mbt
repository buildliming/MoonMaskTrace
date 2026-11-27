///|
let usage : String = "Usage: moon run --target js cmd/main -- input.png output.svg [--mode luma|alpha] [--threshold 0..255]"

///|
priv enum Mode {
  Luma
  Alpha
}

///|
priv struct Arguments {
  input : String
  output : String
  mode : Mode
  threshold : Int
}

///|
suberror CommandError {
  InvalidArguments(String)
  FileError(String)
}

///|
fn parse_arguments(args : ArrayView[String]) -> Arguments raise CommandError {
  guard args.length() >= 2 else {
    raise InvalidArguments("Expected an input PNG and an output SVG path.")
  }
  let mut mode = Luma
  let mut threshold = 128
  let mut index = 2
  while index < args.length() {
    let option = args[index]
    guard index + 1 < args.length() else {
      raise InvalidArguments("Expected a value for \{option}.")
    }
    let value = args[index + 1]
    match option {
      "--mode" =>
        mode = match value {
          "luma" => Luma
          "alpha" => Alpha
          _ => raise InvalidArguments("Expected --mode luma or --mode alpha.")
        }
      "--threshold" => {
        threshold = @string.parse_int(value, base=10) catch {
          _ =>
            raise InvalidArguments(
              "Threshold must be an integer from 0 to 255.",
            )
        }
        guard threshold >= 0 && threshold <= 255 else {
          raise InvalidArguments("Threshold must be an integer from 0 to 255.")
        }
      }
      _ => raise InvalidArguments("Unknown option \{option}.")
    }
    index += 2
  }
  { input: args[0], output: args[1], mode, threshold, }
}

///|
extern "js" fn read_png_file(
  path : String,
  on_error : (String) -> Unit,
) -> FixedArray[Byte] =
  #| (path, onError) => {
  #|   try {
  #|     return require('node:fs').readFileSync(path);
  #|   } catch (error) {
  #|     onError(`Could not read PNG: ${error.message}`);
  #|     return new Uint8Array(0);
  #|   }
  #| }

///|
extern "js" fn write_svg_file(path : String, svg : String) -> String =
  #| (path, svg) => {
  #|   try {
  #|     require('node:fs').writeFileSync(path, svg, 'utf8');
  #|     return '';
  #|   } catch (error) {
  #|     return `Could not write SVG: ${error.message}`;
  #|   }
  #| }

///|
extern "js" fn report_error(message : String, code : Int) -> Unit =
  #| (message, code) => {
  #|   console.error(message);
  #|   process.exitCode = code;
  #| }

///|
fn convert(arguments : Arguments) -> Unit raise {
  let mut failure : String? = None
  let raw = read_png_file(arguments.input, fn(message) {
    failure = Some(message)
  })
  if failure is Some(message) {
    raise FileError(message)
  }
  let image = @image.decode_png(raw.unsafe_reinterpret_as_bytes()).to_rgba8()
  let width = image.width
  let height = image.height
  let data = image.data
  let threshold = arguments.threshold
  let pixels = Array::makei(width * height, fn(index) {
    let offset = index * 4
    let alpha = data[offset + 3].to_int()
    match arguments.mode {
      Alpha => alpha >= threshold
      Luma => {
        let red = data[offset].to_int()
        let green = data[offset + 1].to_int()
        let blue = data[offset + 2].to_int()
        let luma = (red * 299 + green * 587 + blue * 114) / 1000
        alpha != 0 && luma < threshold
      }
    }
  })
  let rings = @trace.trace({ width, height, pixels, })
  let failure = write_svg_file(
    arguments.output,
    @trace.to_svg(width, height, rings),
  )
  if !failure.is_empty() {
    raise FileError(failure)
  }
}

///|
fn main {
  let args = @env.args()[2:]
  if args is ["--help"] || args is ["-h"] {
    println(usage)
    return
  }
  convert(parse_arguments(args)) catch {
    InvalidArguments(message) => report_error(message + "\n" + usage, 2)
    FileError(message) => report_error(message, 1)
    error => report_error(error.to_string(), 1)
  }
}
