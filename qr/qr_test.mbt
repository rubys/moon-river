// Written by bin/oracle, from what the rqrcode gem draws.

///|
test "QR codes are the ones showcase draws" {
  for
    t in [
      ("htt", 21, 960150),
      ("https://smoot", 25, 104012),
      ("https://smooth", 25, 490792),
      ("https://smooth.fly.dev/showcas", 33, 227819),
      ("https://smooth.fly.dev/showcase/2025/boston/s", 41, 673374),
      ("https://smooth.fly.dev/showcase/2025/boston/scores/17/hea", 41, 326330),
      ("https://smooth.fly.dev/showcase/2025/boston/scores/17/heat", 41, 591442),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=ht",
        49, 779781,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.",
        53, 980789,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/bos",
        57, 714675,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/bost",
        57, 413229,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=http",
        69, 328384,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/",
        77, 571896,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.f",
        81, 497567,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?sty",
        89, 497383,
      ),
      (
        "https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style=radio&é=https://smooth.fly.dev/showcase/2025/boston/scores/17/heatlist?style",
        97, 827625,
      ),
    ] {
    let (text, size, sum) = t
    guard @qr.encode(text) is Some(code) else { fail("too long: \{text}") }
    assert_eq(code.size, size)
    let mut mine = 7
    for row in 0..<size {
      for col in 0..<size {
        mine = (mine * 31 + (if code.at(row, col) { 1 } else { 0 })) % 1_000_003
      }
    }
    assert_eq((text.length(), mine), (text.length(), sum))
  }
}

///|
test "text that's too long for a QR code is refused" {
  assert_true(@qr.encode("x".repeat(400)) is None)
}
