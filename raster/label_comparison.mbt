///|
/// Pixel counts for one label present in either mask.
#derive(Debug)
pub(all) struct CategoryComparison {
  label : Int32
  expected_pixels : Int32
  actual_pixels : Int32
  intersection_pixels : Int32
}

///|
pub extend CategoryComparison with Debug::{to_repr}

///|
/// Intersection over union, or 1 when both supports are empty.
pub fn CategoryComparison::iou(self : CategoryComparison) -> Double {
  let intersection = self.intersection_pixels.to_double()
  let union = self.expected_pixels.to_double() +
    self.actual_pixels.to_double() -
    intersection
  if union == 0.0 {
    1.0
  } else {
    intersection / union
  }
}

///|
/// Sørensen–Dice coefficient, or 1 when both supports are empty.
pub fn CategoryComparison::dice(self : CategoryComparison) -> Double {
  let support = self.expected_pixels.to_double() +
    self.actual_pixels.to_double()
  if support == 0.0 {
    1.0
  } else {
    2.0 * self.intersection_pixels.to_double() / support
  }
}

///|
/// Overall agreement and counts for each observed label, in label order.
#derive(Debug)
pub(all) struct LabelComparison {
  matching_pixels : Int32
  different_pixels : Int32
  categories : Array[CategoryComparison]
}

///|
pub extend LabelComparison with Debug::{to_repr}

///|
priv struct CategoryTotals {
  mut expected_pixels : Int32
  mut actual_pixels : Int32
  mut intersection_pixels : Int32
}

///|
fn category_totals(
  categories : Map[Int32, CategoryTotals],
  label : Int32,
) -> CategoryTotals {
  match categories.get(label) {
    Some(totals) => totals
    None => {
      let totals = {
        expected_pixels: 0,
        actual_pixels: 0,
        intersection_pixels: 0,
      }
      categories[label] = totals
      totals
    }
  }
}

///|
/// Compares same-size row-major label rasters. All integer labels, including
/// background, are counted when they appear in either raster.
pub fn compare_labels(
  width : Int32,
  height : Int32,
  expected : Array[Int32],
  actual : Array[Int32],
) -> LabelComparison raise RasterError {
  let count = checked_pixel_count(width, height)
  if expected.length() != count {
    raise InvalidPixelCount(count, expected.length())
  }
  if actual.length() != count {
    raise InvalidPixelCount(count, actual.length())
  }
  let totals : Map[Int32, CategoryTotals] = Map([])
  let mut matching_pixels = 0
  for i in 0..<count {
    let wanted = expected[i]
    let found = actual[i]
    let expected_counts = category_totals(totals, wanted)
    expected_counts.expected_pixels += 1
    if wanted == found {
      expected_counts.actual_pixels += 1
      expected_counts.intersection_pixels += 1
      matching_pixels += 1
    } else {
      let actual_counts = category_totals(totals, found)
      actual_counts.actual_pixels += 1
    }
  }
  let labels = totals.keys().to_array()
  labels.sort()
  let categories = labels.map(label => {
    let item = totals[label]
    {
      label,
      expected_pixels: item.expected_pixels,
      actual_pixels: item.actual_pixels,
      intersection_pixels: item.intersection_pixels,
    }
  })
  { matching_pixels, different_pixels: count - matching_pixels, categories, }
}
