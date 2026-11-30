///|
fn svg_with_children(children : String, extra~ : String = "") -> String {
  "<svg xmlns='http://www.w3.org/2000/svg' width='4' height='3' viewBox='0 0 4 3'\{extra}>\{children}</svg>"
}

///|
fn labelled_path(label : Int32) -> String {
  "<path data-label='\{label}' fill-rule='evenodd' d='M0 0H1V1H0Z'/>"
}

///|
fn assert_rejected(source : String) -> Unit raise {
  let rejected = try {
    ignore(@svgmask.decode(source[:]))
    false
  } catch {
    _ => true
  }
  if !rejected {
    fail("unexpectedly accepted SVG: \{source}")
  }
}

///|
test "the original binary SVG encodes a compound path with a hole" {
  let mask : @trace.Mask = {
    width: 4,
    height: 3,
    pixels: [
      true, true, true, false, true, false, true, false, true, true, true, false,
    ],
  }
  let geometry = @geometry.from_mask(mask)
  let svg = @trace.to_svg(4, 3, geometry.layers[0].rings)
  let decoded = @svgmask.decode(svg[:])
  assert_eq(@geometry.encode(decoded), @geometry.encode(geometry))
  assert_eq(decoded.layers[0].rings.length(), 2)
  assert_true(decoded.layers[0].rings[1].is_hole)
}

///|
test "legacy labeled SVG round-trips and permits a background override" {
  let pixels = [1, 2, 1, 9, 0, 2, 9, 9, 0, 9, 9, 7]
  let original = @geometry.from_labels(4, 3, pixels, background=9)
  let svg = @trace.labels_to_svg(4, 3, original.layers)
  assert_rejected(svg)
  let decoded = @svgmask.decode(svg[:], background=9)
  assert_eq(@geometry.encode(decoded), @geometry.encode(original))
  let recovered = @svgmask.decode(svg[:], background=8)
  assert_eq(recovered.background, 8)
}

///|
test "the root background preserves labeled empty SVGs and can be overridden" {
  let empty = "<svg data-background='23' viewBox='0,0,4,3' height='3' width='4' xmlns='http://www.w3.org/2000/svg'/>"
  let geometry = @svgmask.decode(empty)
  assert_true(geometry.kind is @geometry.Labels)
  assert_eq(geometry.background, 23)
  assert_true(geometry.layers.is_empty())
  let adjusted = @svgmask.decode(empty, background=42)
  assert_eq(adjusted.background, 42)
  let binary = @svgmask.decode(svg_with_children("")[:])
  assert_true(binary.kind is @geometry.Binary)
  assert_true(binary.layers.is_empty())
}

///|
test "XML prolog, comments, and paired empty path elements are supported" {
  let source = "\u{feff}<?xml version='1.0' encoding='UTF-8' standalone='no'?>\n<!--generated-->\n" +
    svg_with_children(
      "<!--annotation--><path fill='#175ea1'\nfill-rule='evenodd' d='m1 0h1v1h-1z'><!--rectangle--></path>",
    ) +
    "\n<!--finished-->"
  let geometry = @svgmask.decode(source[:])
  assert_eq((geometry.width, geometry.height, geometry.background), (4, 3, 0))
  assert_true(geometry.kind is @geometry.Binary)
  assert_eq(geometry.layers[0].rings[0].points[0], @trace.Point::{ x: 1, y: 0, })
}

///|
test "unsupported markup, styles, external references, and invalid paths are rejected" {
  let contour = "M0 0H1V1H0Z"
  for
    children in [
      "<style>path{fill:red}</style>",
      "<g><path fill-rule='evenodd' d='\{contour}'/></g>",
      "<use href='https://example.org/x.svg#mask'/>",
      "<image href='image.png'/>",
      "<path style='fill-opacity:0' fill-rule='evenodd' d='\{contour}'/>",
      "<path transform='translate(1 0)' fill-rule='evenodd' d='\{contour}'/>",
      "<path opacity='0.5' fill-rule='evenodd' d='\{contour}'/>",
      "<path id='p' fill-rule='evenodd' d='\{contour}'/>",
      "<path fill='url(#pattern)' fill-rule='evenodd' d='\{contour}'/>",
      "<path fill='none' fill-rule='evenodd' d='\{contour}'/>",
      "<path fill='transparent' fill-rule='evenodd' d='\{contour}'/>",
      "<path fill-rule='nonzero' d='\{contour}'/>",
      "<path d='\{contour}'/>",
      "<path fill-rule='evenodd'/>",
      "<path fill-rule='evenodd' d=''/>",
      "<path fill-rule='evenodd' d='M0 0Q1 0 1 1L0 1Z'/>",
      "<path fill-rule='evenodd' d='M0 0H5V1H0Z'/>",
      "<path fill-rule='evenodd' d='M-1 0H1V1H-1Z'/>",
      "<path fill-rule='evenodd' d='M0 0&#72;1V1H0Z'/>",
      "<path fill-rule='evenodd'd='\{contour}'/>",
      "<path fill-rule='evenodd' d='\{contour}' d='\{contour}'/>",
      "<path fill-rule='evenodd' d='\{contour}'>text</path>",
      "<path fill-rule='evenodd' d='\{contour}'>",
    ] {
    assert_rejected(svg_with_children(children))
  }
  assert_rejected(svg_with_children("", extra=" style='opacity:0'"))
  assert_rejected(
    "<!DOCTYPE svg [<!ENTITY hello SYSTEM 'image.svg'>]>" +
    svg_with_children(""),
  )
  assert_rejected(
    "<?xml-stylesheet href='external.css'?>" + svg_with_children(""),
  )
  assert_rejected("<!-- malformed -- comment -->" + svg_with_children(""))
  assert_rejected(svg_with_children("") + "<svg/>")
}

///|
test "canvas constraints and label conflicts are enforced" {
  let prefix = "<svg xmlns='http://www.w3.org/2000/svg' "
  for
    canvas in [
      "width='0' height='3' viewBox='0 0 0 3'", "width='4px' height='3' viewBox='0 0 4 3'",
      "width='4' height='3' viewBox='1 0 4 3'", "width='4' height='3' viewBox='0 0 4 4'",
      "width='4' height='3'", "width='4' height='3' viewBox='0 0 4 3 0'", "width='4' height='3' viewBox='0,0,,4,3'",
      "width='4' height='3' viewBox='0,0,4,3,'", "width='65536' height='65536' viewBox='0 0 65536 65536'",
    ] {
    assert_rejected(prefix + canvas + "/>")
  }
  let binary = "<path fill-rule='evenodd' d='M0 0H1V1H0Z'/>"
  assert_rejected(svg_with_children(labelled_path(1) + labelled_path(1)))
  assert_rejected(svg_with_children(binary + binary))
  assert_rejected(svg_with_children(binary + labelled_path(1)))
  assert_rejected(svg_with_children(labelled_path(1) + binary))
  assert_rejected(
    svg_with_children(labelled_path(7), extra=" data-background='7'"),
  )
  assert_rejected(svg_with_children(binary, extra=" data-background='0'"))
  assert_rejected(svg_with_children(labelled_path(256)))
  assert_rejected(svg_with_children("", extra=" data-background='-1'"))
}
