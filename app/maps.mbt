// Where a place is on the maps. The maps themselves are showcase's, which d3-geo drew (utils/mapper there), so these
// are d3's projections, with the numbers that were used: a place has to land where the coast was drawn for it.

///|
/// A map: its name, the degrees it's for, and how those become points on it.
priv struct Chart {
  name : String
  /// South, north, west and east.
  within : (Double, Double, Double, Double)
  project : (Double, Double) -> (Double, Double)?
}

///|
priv enum Conic {
  EqualArea
  Conformal
  Equidistant
}

///|
fn radians(degrees : Double) -> Double {
  degrees * @math.PI / 180.0
}

///|
/// The curve itself, between two parallels: from radians to a plane.
fn Conic::raw(
  self : Conic,
  south : Double,
  north : Double,
) -> (Double, Double) -> (Double, Double) {
  let sin = @math.sin
  let cos = @math.cos
  match self {
    EqualArea => {
      let n = (sin(south) + sin(north)) / 2.0
      let c = 1.0 + sin(south) * (2.0 * n - sin(south))
      let r0 = c.sqrt() / n
      (x, y) => {
        let r = (c - 2.0 * n * sin(y)).sqrt() / n
        (r * sin(x * n), r0 - r * cos(x * n))
      }
    }
    Conformal => {
      let t = y => @math.tan((@math.PI / 2.0 + y) / 2.0)
      let n = @math.ln(cos(south) / cos(north)) / @math.ln(t(north) / t(south))
      let f = cos(south) * @math.pow(t(south), n) / n
      (x, y) => {
        let r = f / @math.pow(t(y), n)
        (r * sin(n * x), f - r * cos(n * x))
      }
    }
    Equidistant => {
      let n = (cos(south) - cos(north)) / (north - south)
      let g = cos(south) / n + south
      (x, y) => ((g - y) * sin(n * x), g - (g - y) * cos(n * x))
    }
  }
}

///|
/// From longitude and latitude to a point, with `center` (after `turn`) at `to`.
fn Conic::onto(
  self : Conic,
  parallels : (Double, Double),
  turn : Double,
  center : (Double, Double),
  scale : Double,
  to : (Double, Double),
) -> (Double, Double) -> (Double, Double) {
  let raw = self.raw(radians(parallels.0), radians(parallels.1))
  let (cx, cy) = raw(radians(center.0), radians(center.1))
  (longitude, latitude) => {
    let (x, y) = raw(radians(longitude + turn), radians(latitude))
    (to.0 + scale * (x - cx), to.1 - scale * (y - cy))
  }
}

///|
/// The United States, with Hawaii below them, and what of Canada is near.
fn united_states() -> (Double, Double) -> (Double, Double)? {
  let main = EqualArea.onto(
    (29.5, 45.5),
    96.0,
    (-0.6, 38.7),
    1070.0,
    (480.0, 250.0),
  )
  let hawaii = EqualArea.onto(
    (8.0, 18.0),
    157.0,
    (-3.0, 19.9),
    1070.0,
    (480.0 - 0.205 * 1070.0, 250.0 + 0.212 * 1070.0),
  )
  // Each has its own part of the picture, in terms of the scale.
  let inside = (p : (Double, Double), west, north, east, south) => {
    p.0 >= 480.0 + west * 1070.0 &&
    p.0 <= 480.0 + east * 1070.0 &&
    p.1 >= 250.0 + north * 1070.0 &&
    p.1 <= 250.0 + south * 1070.0
  }
  (longitude, latitude) => {
    let p = main(longitude, latitude)
    let h = hawaii(longitude, latitude)
    if inside(p, -0.455, -0.238, 0.455, 0.238) {
      Some(p)
    } else if inside(h, -0.214, 0.166, -0.115, 0.234) {
      Some(h)
    } else if latitude > 49.0 &&
      latitude < 55.0 &&
      longitude > -120.0 &&
      longitude < -110.0 {
      // Alberta is above the picture, so it's moved to be in it.
      Some((p.0 - 50.0, p.1 + 40.0))
    } else {
      None
    }
  }
}

///|
/// In the order that the arrows go.
let charts : Array[Chart] = {
  let middle = (480.0, 250.0)
  let all = (f : (Double, Double) -> (Double, Double)) => {
    (longitude, latitude) => Some(f(longitude, latitude))
  }
  [
    {
      name: "us",
      within: (21.0, 54.0, -160.0, -66.0),
      project: united_states(),
    },
    {
      name: "eu",
      within: (35.0, 75.0, -25.0, 45.0),
      project: all(
        Conformal.onto((35.0, 65.0), -20.0, (0.0, 52.0), 1000.0, middle),
      ),
    },
    {
      name: "au",
      within: (-45.0, -10.0, 110.0, 155.0),
      project: all(
        Conformal.onto((-18.0, -36.0), -132.0, (13.0, -25.0), 750.0, middle),
      ),
    },
    {
      name: "jp",
      within: (24.0, 46.0, 122.0, 153.0),
      project: all(
        Equidistant.onto((24.0, 46.0), -137.0, (0.0, 36.0), 1000.0, middle),
      ),
    },
  ]
}

///|
/// A place's dot.
priv struct Dot {
  place : Place
  x : Int32
  y : Int32
}

///|
/// Every map with the places that are on it, by key, so that dots over each other are always the same way up.
fn on_maps(places : Array[Place]) -> Array[(String, Array[Dot])] {
  let places = places.copy()
  places.sort_by((a, b) => a.key.lexical_compare(b.key))
  let round = (x : Double) => (x + 0.5).floor().to_int()
  charts.map(chart => {
    let (south, north, west, east) = chart.within
    let dots = places.filter_map(place => {
      guard place.at is Some((latitude, longitude)) &&
        latitude >= south &&
        latitude <= north &&
        longitude >= west &&
        longitude <= east &&
        (chart.project)(longitude, latitude) is Some((x, y)) else {
        return None
      }
      Some({ place, x: round(x), y: round(y), })
    })
    (chart.name, dots)
  })
}
