///|
pub(all) suberror SvgError {
  InvalidPath(Int32, String)
  InvalidSvg(String)
}

///|
priv struct PathCursor {
  data : StringView
  mut offset : Int32
}

///|
fn PathCursor::peek(self : PathCursor) -> Char {
  self.data.get_char(self.offset).unwrap_or('\u0000')
}

///|
fn PathCursor::skip_space(self : PathCursor) -> Unit {
  while self.peek() is (' ' | '\t' | '\r' | '\n') {
    self.offset += 1
  }
}

///|
fn is_path_digit(token : Char) -> Bool {
  token >= '0' && token <= '9'
}

///|
fn PathCursor::integer(
  self : PathCursor,
  allow_comma : Bool,
) -> Int32 raise SvgError {
  self.skip_space()
  if allow_comma && self.peek() == ',' {
    self.offset += 1
    self.skip_space()
  }
  let start = self.offset
  let sign = self.peek()
  if sign == '-' || sign == '+' {
    self.offset += 1
  }
  if !is_path_digit(self.peek()) {
    raise InvalidPath(start, "expected a signed 32-bit integer coordinate")
  }
  let limit = if sign == '-' { 2147483648L } else { 2147483647L }
  let mut magnitude = 0L
  while is_path_digit(self.peek()) {
    let digit = self.peek().to_int() - '0'.to_int()
    magnitude = magnitude * 10L + digit.to_int64()
    if magnitude > limit {
      raise InvalidPath(start, "coordinate is outside the signed 32-bit range")
    }
    self.offset += 1
  }
  (if sign == '-' { -magnitude } else { magnitude }).to_int()
}

///|
fn relative_coordinate(
  base : Int32,
  value : Int32,
  at : Int32,
) -> Int32 raise SvgError {
  let result = base.to_int64() + value.to_int64()
  if result < -2147483648L || result > 2147483647L {
    raise InvalidPath(
      at, "relative coordinate is outside the signed 32-bit range",
    )
  }
  result.to_int()
}

///|
fn PathCursor::destination(
  self : PathCursor,
  command : Char,
  current : @trace.Point,
  repeated : Bool,
) -> @trace.Point raise SvgError {
  let at = self.offset
  let first = self.integer(repeated)
  match command {
    'H' => { x: first, y: current.y, }
    'h' => { x: relative_coordinate(current.x, first, at), y: current.y, }
    'V' => { x: current.x, y: first, }
    'v' => { x: current.x, y: relative_coordinate(current.y, first, at), }
    'm' | 'l' => {
      let second_at = self.offset
      let second = self.integer(true)
      {
        x: relative_coordinate(current.x, first, at),
        y: relative_coordinate(current.y, second, second_at),
      }
    }
    _ => { x: first, y: self.integer(true), }
  }
}

///|
fn close_path_ring(
  points : Array[@trace.Point],
  at : Int32,
) -> @trace.Ring raise SvgError {
  if points.length() > 1 && points[points.length() - 1] == points[0] {
    ignore(points.pop())
  }
  if points.length() < 4 {
    raise InvalidPath(at, "a closed ring needs at least four vertices")
  }
  let first = points[0]
  let last = points[points.length() - 1]
  if first.x != last.x && first.y != last.y {
    raise InvalidPath(at, "closing edge must be axis-aligned")
  }
  // Coordinates can span the full signed 32-bit range. Integrating x dy with
  // arbitrary precision keeps winding exact even for such a rectangle.
  let zero = @bigint.BigInt::from_int(0)
  let mut area = zero
  let mut previous = last
  for point in points {
    if point.x == previous.x {
      let x = @bigint.BigInt::from_int(point.x)
      let dy = @bigint.BigInt::from_int64(
        point.y.to_int64() - previous.y.to_int64(),
      )
      area += x * dy
    }
    previous = point
  }
  if area == zero {
    raise InvalidPath(at, "a closed ring needs nonzero signed area")
  }
  { points, is_hole: area < zero, }
}

///|
/// Parses closed, axis-aligned SVG subpaths with signed 32-bit coordinates.
/// Supports M/L/H/V/Z and their relative forms, including repeated operands.
/// Errors carry a zero-based UTF-16 offset into the input. The `is_hole` flag
/// records winding only. Path filling uses the even-odd rule downstream.
pub fn parse_path(data : StringView) -> Array[@trace.Ring] raise SvgError {
  let cursor = { data, offset: 0, }
  let rings = []
  let mut points : Array[@trace.Point] = []
  let mut current : @trace.Point = { x: 0, y: 0, }
  let mut has_move = false
  let mut repeated : Char? = None
  while true {
    cursor.skip_space()
    let at = cursor.offset
    if at == data.length() {
      break
    }
    let token = cursor.peek()
    let explicit = token
      is ('M' | 'm' | 'L' | 'l' | 'H' | 'h' | 'V' | 'v' | 'Z' | 'z')
    let command = if explicit {
      cursor.offset += 1
      token
    } else if (token >= 'A' && token <= 'Z') || (token >= 'a' && token <= 'z') {
      raise InvalidPath(at, "unsupported SVG path command \{token}")
    } else {
      guard repeated is Some(previous) else {
        raise InvalidPath(at, "expected an SVG path command")
      }
      previous
    }
    if !has_move && command != 'M' && command != 'm' {
      raise InvalidPath(at, "path must begin with M or m")
    }
    match command {
      'M' | 'm' => {
        if !points.is_empty() {
          raise InvalidPath(at, "subpath needs Z before a new move")
        }
        current = cursor.destination(command, current, false)
        points.push(current)
        has_move = true
        repeated = Some(if command == 'M' { 'L' } else { 'l' })
      }
      'Z' | 'z' => {
        if points.is_empty() {
          raise InvalidPath(at, "Z has no open subpath")
        }
        rings.push(close_path_ring(points, at))
        current = points[0]
        points = []
        repeated = None
      }
      _ => {
        if points.is_empty() {
          points.push(current)
        }
        let next = cursor.destination(command, current, !explicit)
        if next.x != current.x && next.y != current.y {
          raise InvalidPath(at, "line segment must be axis-aligned")
        }
        if next != current {
          points.push(next)
        }
        current = next
        repeated = Some(command)
      }
    }
  }
  if !points.is_empty() {
    raise InvalidPath(cursor.offset, "subpath is missing a closing Z")
  }
  rings
}
