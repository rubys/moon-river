///|
test "times are read as they're written, every day for 150 years" {
  for day in 0L..<54787L {
    let now = day * 86400 + day * 7919 % 86400
    assert_eq(seconds(stamp(now)), Some(now))
  }
  assert_eq(stamp(1798450200), "2026-12-28 09:30:00 UTC")
}

///|
/// As in the bucket now.
test "times that Ruby wrote" {
  assert_eq(seconds("2026-12-28 09:30:00.123456789 UTC"), Some(1798450200))
  assert_eq(seconds("2026-12-28 09:30:00 UTC"), Some(1798450200))
  for
    bad in [
      "", "yesterday", "2026-12-28 09:30:00 +0500", "2026-13-28 09:30:00 UTC", "2026/12/28 09:30:00 UTC",
      "2026-12-28T09:30:00Z",
    ] {
    assert_eq(seconds(bad), None)
  }
}

///|
test "what's sent next is always newer" {
  let now = 1798450200L
  assert_eq(after(now, ""), stamp(now))
  assert_eq(after(now, stamp(now - 1)), stamp(now))
  assert_eq(after(now, stamp(now)), stamp(now + 1))
  // Another machine's clock was ahead.
  assert_eq(after(now, stamp(now + 500)), stamp(now + 501))
  assert_eq(after(now, "2026-12-28 09:30:00.9 UTC"), stamp(now + 1))
}

///|
/// What Ruby's aws-sigv4 makes of it.
test "an address that needs headers" {
  let cloud : Cloud = {
    endpoint: "https://fly.storage.tigris.dev",
    bucket: "my-bucket",
    region: "auto",
    id: "tid_made_up",
    secret: "tsec_made/up+key",
  }
  assert_eq(
    cloud.address(
      "PUT",
      "db/2027-alpha.sqlite3",
      now=1798450200,
      lasting=300,
      headers=Map([(WRITER, "abc"), (CHANGED, "2026-12-28 09:30:00 UTC")]),
    ),
    "https://my-bucket.fly.storage.tigris.dev/db/2027-alpha.sqlite3?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=tid_made_up%2F20261228%2Fauto%2Fs3%2Faws4_request&X-Amz-Date=20261228T093000Z&X-Amz-Expires=300&X-Amz-SignedHeaders=host%3Bx-amz-meta-last-modified%3Bx-amz-meta-writer&X-Amz-Signature=56f0541a4f7099ad2a39fdf08d12a13a294141434ebea559b7d9c565c0ad6e00",
  )
}
