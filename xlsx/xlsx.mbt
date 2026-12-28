// Spreadsheets for Excel, Numbers and the like: plain tables, with a heading that stays in sight.
// A .xlsx file is a ZIP of XML. Nothing in it is compressed here, which is allowed, and is why this is short.

///|
/// A sheet's name, and its rows. The first is the heading.
pub(all) struct Sheet {
  name : String
  rows : Array[Array[Cell]]
}

///|
pub(all) enum Cell {
  Empty
  Number(Double)
  Text(String)
}

///|
/// The file.
pub fn write(sheets : Array[Sheet]) -> Bytes {
  // Excel doesn't open one without any.
  let sheets = if sheets.is_empty() {
    [{ name: "Empty", rows: [], }]
  } else {
    sheets
  }
  let names = sheet_names(sheets.map(s => s.name))
  let files : Array[(String, String)] = []
  let types = StringBuilder()
  let listed = StringBuilder()
  let related = StringBuilder()
  for i, sheet in sheets {
    let n = i + 1
    types.write_string(
      "<Override PartName=\"/xl/worksheets/sheet\{n}.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml\"/>",
    )
    listed.write_string(
      "<sheet name=\"\{escaped(names[i])}\" sheetId=\"\{n}\" r:id=\"rId\{n}\"/>",
    )
    related.write_string(
      "<Relationship Id=\"rId\{n}\" Type=\"\{OFFICE}/relationships/worksheet\" Target=\"worksheets/sheet\{n}.xml\"/>",
    )
    files.push(("xl/worksheets/sheet\{n}.xml", worksheet(sheet)))
  }
  let last = sheets.length() + 1
  let package_ = "http://schemas.openxmlformats.org/package/2006"
  zip(
    [
      (
        "[Content_Types].xml",
        "\{XML}<Types xmlns=\"\{package_}/content-types\"><Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/><Default Extension=\"xml\" ContentType=\"application/xml\"/><Override PartName=\"/xl/workbook.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml\"/><Override PartName=\"/xl/styles.xml\" ContentType=\"application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml\"/>\{types}</Types>",
      ),
      (
        "_rels/.rels",
        "\{XML}<Relationships xmlns=\"\{package_}/relationships\"><Relationship Id=\"rId1\" Type=\"\{OFFICE}/relationships/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>",
      ),
      (
        "xl/workbook.xml",
        "\{XML}<workbook xmlns=\"\{MAIN}\" xmlns:r=\"\{OFFICE}/relationships\"><sheets>\{listed}</sheets></workbook>",
      ),
      (
        "xl/_rels/workbook.xml.rels",
        "\{XML}<Relationships xmlns=\"\{package_}/relationships\">\{related}<Relationship Id=\"rId\{last}\" Type=\"\{OFFICE}/relationships/styles\" Target=\"styles.xml\"/></Relationships>",
      ),
      // Style 1 is bold, for headings.
      (
        "xl/styles.xml",
        "\{XML}<styleSheet xmlns=\"\{MAIN}\"><fonts count=\"2\"><font><sz val=\"11\"/><name val=\"Calibri\"/></font><font><b/><sz val=\"11\"/><name val=\"Calibri\"/></font></fonts><fills count=\"2\"><fill><patternFill patternType=\"none\"/></fill><fill><patternFill patternType=\"gray125\"/></fill></fills><borders count=\"1\"><border><left/><right/><top/><bottom/><diagonal/></border></borders><cellStyleXfs count=\"1\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\"/></cellStyleXfs><cellXfs count=\"2\"><xf numFmtId=\"0\" fontId=\"0\" fillId=\"0\" borderId=\"0\" xfId=\"0\"/><xf numFmtId=\"0\" fontId=\"1\" fillId=\"0\" borderId=\"0\" xfId=\"0\" applyFont=\"1\"/></cellXfs></styleSheet>",
      ),
      ..files,
    ],
  )
}

///|
const XML = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"

///|
const MAIN = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"

///|
const OFFICE = "http://schemas.openxmlformats.org/officeDocument/2006"

///|
fn worksheet(sheet : Sheet) -> String {
  let out = StringBuilder()
  out.write_string("\{XML}<worksheet xmlns=\"\{MAIN}\">")
  if !sheet.rows.is_empty() {
    out.write_string(
      "<sheetViews><sheetView workbookViewId=\"0\"><pane ySplit=\"1\" topLeftCell=\"A2\" activePane=\"bottomLeft\" state=\"frozen\"/></sheetView></sheetViews>",
    )
    // Columns as wide as what's in them, within reason.
    let widths : Array[Int32] = []
    for row in sheet.rows {
      for i, cell in row {
        let wide = match cell {
          Empty => 0
          Number(n) => number(n).length()
          Text(text) => text.length()
        }
        if i == widths.length() {
          widths.push(6)
        }
        if wide > widths[i] {
          widths[i] = wide
        }
      }
    }
    if !widths.is_empty() {
      out.write_string("<cols>")
      for i, wide in widths {
        let wide = if wide > 50 { 50 } else { wide + 2 }
        out.write_string(
          "<col min=\"\{i + 1}\" max=\"\{i + 1}\" width=\"\{wide}\" customWidth=\"1\"/>",
        )
      }
      out.write_string("</cols>")
    }
  }
  out.write_string("<sheetData>")
  for r, row in sheet.rows {
    out.write_string("<row r=\"\{r + 1}\">")
    for i, cell in row {
      let at = "r=\"\{column(i)}\{r + 1}\"\{if r == 0 { " s=\"1\"" } else { "" }}"
      match cell {
        Empty => ()
        Number(n) => out.write_string("<c \{at}><v>\{number(n)}</v></c>")
        Text(text) =>
          out.write_string(
            "<c \{at} t=\"inlineStr\"><is><t xml:space=\"preserve\">\{escaped(text)}</t></is></c>",
          )
      }
    }
    out.write_string("</row>")
  }
  out.write_string("</sheetData></worksheet>")
  out.to_string()
}

///|
fn number(n : Double) -> String {
  let whole = n.to_int64()
  if whole.to_double() == n {
    whole.to_string()
  } else {
    n.to_string()
  }
}

///|
/// A, B, and so on to Z, and then AA.
fn column(i : Int32) -> String {
  let last = (i % 26 + 'A'.to_int()).unsafe_to_char().to_string()
  if i < 26 {
    last
  } else {
    column(i / 26 - 1) + last
  }
}

///|
/// Without the control characters that XML can't have.
fn escaped(text : String) -> String {
  let out = StringBuilder()
  for c in text {
    match c {
      '&' => out.write_string("&amp;")
      '<' => out.write_string("&lt;")
      '>' => out.write_string("&gt;")
      '"' => out.write_string("&quot;")
      '\n' | '\t' => out.write_char(c)
      _ =>
        if c >= ' ' && c != '\u{fffe}' && c != '\u{ffff}' {
          out.write_char(c)
        }
    }
  }
  out.to_string()
}

///|
/// As Excel allows: at most 31 characters, some not at all, and none the same, whatever the case.
fn sheet_names(names : Array[String]) -> Array[String] {
  let used : Map[String, Unit] = Map([])
  names.map(name => {
    let letters = name
      .iter()
      .map(c => if "[]:*?/\\".contains_char(c) { ' ' } else { c })
      .to_array()
    // Counted as Excel does, in UTF-16.
    let short = (most : Int32) => {
      let out = StringBuilder()
      let mut n = 0
      for c in letters {
        n += c.utf16_len()
        if n > most {
          break
        }
        out.write_char(c)
      }
      out.to_string().trim(chars=" '").to_owned()
    }
    let base = short(31)
    let base = if base == "" { "Sheet" } else { base }
    let mut unique = base
    let mut n = 2
    while used.contains(unique.to_lower()) {
      unique = "\{if short(26) == "" { "Sheet" } else { short(26) }} (\{n})"
      n += 1
    }
    used[unique.to_lower()] = ()
    unique
  })
}
