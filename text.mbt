///|
priv struct Boundary {
  scalars : Int32
  utf8 : Int32
  utf16 : Int32
}

///|
priv struct PreparedText {
  original : String
  units : Array[Int32]
  boundaries : Array[Boundary]
}

///|
// This ceiling keeps UTF-8 offsets representable even for three-byte BMP
// characters. Limits apply to the original text before any folding.
let max_safe_utf16 : Int32 = 715_827_882

///|
fn is_ascii_whitespace(code : Int32) -> Bool {
  code == 32 || code == 9 || code == 13 || code == 10
}

///|
fn prepare(
  document : Document,
  mode : TextMode,
) -> PreparedText raise PassageError {
  let text = document.text
  let chars = text.code_units()
  let units = []
  let boundaries = [{ scalars: 0, utf8: 0, utf16: 0, }]
  let mut scalar = 0
  let mut utf8 = 0
  let mut offset = 0
  let mut previous_whitespace = false
  let folds_whitespace = mode == FoldAsciiWhitespace ||
    mode == FoldAsciiCaseWhitespace
  let folds_case = mode == FoldAsciiCase || mode == FoldAsciiCaseWhitespace
  while offset < chars.length() {
    let first = chars[offset].to_int()
    let code = if first.is_leading_surrogate() {
      guard offset + 1 < chars.length() else {
        raise InvalidUnicode(document.id, offset)
      }
      let second = chars[offset + 1].to_int()
      guard second.is_trailing_surrogate() else {
        raise InvalidUnicode(document.id, offset)
      }
      0x10000 + ((first - 0xD800) << 10) + second - 0xDC00
    } else {
      guard !first.is_trailing_surrogate() else {
        raise InvalidUnicode(document.id, offset)
      }
      first
    }
    offset += if code > 0xFFFF { 2 } else { 1 }
    utf8 += if code < 0x80 {
      1
    } else if code < 0x800 {
      2
    } else if code <= 0xFFFF {
      3
    } else {
      4
    }
    scalar += 1
    let after = { scalars: scalar, utf8, utf16: offset, }
    let whitespace = folds_whitespace && is_ascii_whitespace(code)
    if whitespace && previous_whitespace {
      boundaries[boundaries.length() - 1] = after
    } else {
      let unit = if whitespace {
        32
      } else if folds_case && code >= 65 && code <= 90 {
        code + 32
      } else {
        code
      }
      units.push(unit)
      boundaries.push(after)
    }
    previous_whitespace = whitespace
  }
  { original: text, units, boundaries, }
}

///|
fn PreparedText::coordinates(
  self : PreparedText,
  start : Int32,
  end : Int32,
) -> TextSpan {
  let a = self.boundaries[start]
  let b = self.boundaries[end]
  {
    units: { start, end, },
    scalars: { start: a.scalars, end: b.scalars, },
    utf8: { start: a.utf8, end: b.utf8, },
    utf16: { start: a.utf16, end: b.utf16, },
  }
}

///|
fn PreparedText::unit_boundary(self : PreparedText, utf16 : Int32) -> Int32? {
  let mut lo = 0
  let mut hi = self.boundaries.length()
  while lo < hi {
    let mid = lo + (hi - lo) / 2
    let offset = self.boundaries[mid].utf16
    if offset == utf16 {
      return Some(mid)
    }
    if offset < utf16 {
      lo = mid + 1
    } else {
      hi = mid
    }
  }
  None
}

///|
fn PreparedText::agrees_with(self : PreparedText, span : TextSpan) -> Bool {
  let { start, end, } = span.units
  start >= 0 &&
  start < end &&
  end <= self.units.length() &&
  self.coordinates(start, end) == span
}

///|
fn original_slice(text : PreparedText, span : TextSpan) -> String {
  text.original[span.utf16.start:span.utf16.end].to_owned()
}
