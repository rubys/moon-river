///|
test "SHA-256 and HMAC, as the standards have them" {
  assert_eq(
    hex(sha256(b"")),
    "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  assert_eq(
    hex(sha256(b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq")),
    "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1",
  )
  assert_eq(
    hex(hmac(b"Jefe", b"what do ya want for nothing?")),
    "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843",
  )
  assert_eq(
    hex(
      hmac(
        Bytes::make(131, b'\xaa'),
        b"Test Using Larger Than Block-Size Key - Hash Key First",
      ),
    ),
    "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54",
  )
}

///|
/// The example in Amazon's own description of this.
test "an address that Amazon signed" {
  let cloud : Cloud = {
    endpoint: "https://s3.amazonaws.com",
    bucket: "examplebucket",
    region: "us-east-1",
    id: "AKIAIOSFODNN7EXAMPLE",
    secret: "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
  }
  assert_eq(
    cloud.address("GET", "test.txt", now=1369353600, lasting=86400),
    "https://examplebucket.s3.amazonaws.com/test.txt?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=AKIAIOSFODNN7EXAMPLE%2F20130524%2Fus-east-1%2Fs3%2Faws4_request&X-Amz-Date=20130524T000000Z&X-Amz-Expires=86400&X-Amz-SignedHeaders=host&X-Amz-Signature=aeeed9bbccd4d02ee5c0109b86d86835f995330da4c265957d157751f604d404",
  )
}

///|
/// What Ruby's aws-sigv4 makes of the same made-up keys.
test "addresses as showcase signs them" {
  let cloud = (endpoint : String) => {
    (
      {
        endpoint,
        bucket: "my-bucket",
        region: "auto",
        id: "tid_made_up",
        secret: "tsec_made/up+key",
      } : Cloud)
  }
  assert_eq(
    cloud("https://fly.storage.tigris.dev").address(
      "GET",
      "abc123xyz",
      now=1798450200,
      lasting=3600,
    ),
    "https://my-bucket.fly.storage.tigris.dev/abc123xyz?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=tid_made_up%2F20261228%2Fauto%2Fs3%2Faws4_request&X-Amz-Date=20261228T093000Z&X-Amz-Expires=3600&X-Amz-SignedHeaders=host&X-Amz-Signature=3d609dd5736ce245daa9747e04a5c2521c8309f284668af34cbe0468f8147a87",
  )
  assert_eq(
    cloud("https://fly.storage.tigris.dev").address(
      "PUT",
      "a b/ü+~.mp3",
      now=1709164799,
      lasting=300,
    ),
    "https://my-bucket.fly.storage.tigris.dev/a%20b/%C3%BC%2B~.mp3?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=tid_made_up%2F20240228%2Fauto%2Fs3%2Faws4_request&X-Amz-Date=20240228T235959Z&X-Amz-Expires=300&X-Amz-SignedHeaders=host&X-Amz-Signature=d3dfeb8e72de8a6407878ecc869f8c8e3ea95540786a38b9a52ae51d73fc0e3a",
  )
  assert_eq(
    cloud("http://127.0.0.1:9100").address(
      "GET",
      "k3y",
      now=951782400,
      lasting=3600,
    ),
    "http://127.0.0.1:9100/my-bucket/k3y?X-Amz-Algorithm=AWS4-HMAC-SHA256&X-Amz-Credential=tid_made_up%2F20000229%2Fauto%2Fs3%2Faws4_request&X-Amz-Date=20000229T000000Z&X-Amz-Expires=3600&X-Amz-SignedHeaders=host&X-Amz-Signature=1b9e74e5fee410687423171eadf8ee795f0d3cf24d8eef092c673750f5946419",
  )
}
