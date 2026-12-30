///|
fn request(
  meth : String,
  target : String,
  headers : Map[String, String],
  body~ : Bytes = b"",
) -> @web.Request raise {
  @web.Request::new(meth, target, headers, body)
}

///|
test "what a user typed can't become markup" {
  let out = @web.Out::new()
  out.put("<script>alert('x') & \"y\"</script>")
  assert_eq(
    out.html().text(),
    "&lt;script&gt;alert(&#39;x&#39;) &amp; &quot;y&quot;&lt;/script&gt;",
  )
  assert_eq(
    @web.tag("a", [("href", Some("\"><b>")), ("title", None)]).text(),
    "<a href=\"&quot;&gt;&lt;b&gt;\">",
  )
}

///|
test "queries and forms are read, the last value counting" {
  let r = request(
    "POST",
    "/x?a=1&b=%C3%A9+%2B",
    { "content-type": "application/x-www-form-urlencoded" },
    body=b"a=2&studio%5Bname%5D=O%27Hara&empty=&bad=%zz%4",
  )
  @debug.assert_eq(r.params.get("a"), Some("2"))
  @debug.assert_eq(r.params.get("b"), Some("é +"))
  @debug.assert_eq(r.params.expect("studio").text("name"), Some("O'Hara"))
  @debug.assert_eq(r.params.get("empty"), Some(""))
  @debug.assert_eq(r.params.get("missing"), None)
  @debug.assert_eq(r.params.get("bad"), Some("%zz%4"))
  assert_true((Some(r.params.expect("person")) catch { _ => None }) is None)
}

///|
test "a form's _method stands for POST only" {
  let form = { "content-type": "application/x-www-form-urlencoded" }
  assert_eq(request("POST", "/x", form, body=b"_method=delete").meth, "DELETE")
  assert_eq(request("POST", "/x", form, body=b"_method=trace").meth, "POST")
  assert_eq(request("GET", "/x?_method=delete", {}).meth, "GET")
}

///|
test "forms from other sites are refused" {
  let forged = (meth, headers) => request(meth, "/x", headers).is_forged()
  assert_true(forged("POST", { "sec-fetch-site": "cross-site" }))
  assert_true(forged("POST", { "sec-fetch-site": "same-site" }))
  assert_false(forged("POST", { "sec-fetch-site": "same-origin" }))
  assert_false(forged("GET", { "sec-fetch-site": "cross-site" }))
  // Safari before 16.4.
  assert_true(
    forged("POST", {
      "origin": "https://evil.example",
      "host": "showcase.party",
    }),
  )
  assert_true(forged("POST", { "origin": "null", "host": "showcase.party" }))
  assert_false(
    forged("POST", {
      "origin": "https://showcase.party",
      "host": "showcase.party",
    }),
  )
  assert_false(
    forged("POST", {
      "origin": "https://showcase.party",
      "host": "127.0.0.1:3000",
      "x-forwarded-host": "showcase.party",
    }),
  )
}

///|
test "a notice survives the trip through a cookie" {
  let said = "O'Hara; \"Sons\" = été\r\nSet-Cookie: x=y"
  let set = @web.Response::redirect("/studios")
    .with_notice(said, root="/showcase")
    .header("set-cookie")
    .unwrap()
  assert_false(set.contains("\n"))
  @debug.assert_eq(
    request("GET", "/", { "cookie": "other=1; " + @web.cut(set, ";").0 }).notice(),
    Some(said),
  )
}

///|
#derive(Debug, Shrink)
struct Sent {
  text : String
  file : Array[Int32]
}

///|
impl @quickcheck.Arbitrary for Sent with fn arbitrary(size, rs) {
  // Bytes a boundary is made of come up often, so near misses do too.
  let bytes = [13, 10, 45, 66, 0, 255]
  {
    text: @quickcheck.Arbitrary::arbitrary(size, rs),
    file: Array::makei((rs.next_positive_int() % 40).abs(), _ => {
      bytes[(rs.next_positive_int() % 6).abs()]
    }),
  }
}

///|
test "files arrive byte for byte" {
  @quickcheck.check(
    (s : Sent) => {
      let data = Bytes::from_array(s.file.map(n => n.to_byte()))
      let body = Buffer()
      let text = s.text.replace_all(old="\r\n--B", new="")
      body.write_bytesview(
        @utf8.encode(
          "--Bz\r\nContent-Disposition: form-data; name=\"solo[text]\"\r\n\r\n\{text}\r\n--Bz\r\nContent-Disposition: form-data; name=\"solo[song]\"; filename=\"a;%22b.mp3\"\r\nContent-Type: audio/mpeg\r\n\r\n",
        ),
      )
      body.write_bytesview(data)
      body.write_bytesview(b"\r\n--Bz--\r\n")
      let p = @web.parse_multipart(
        "multipart/form-data; boundary=Bz",
        body.to_bytes(),
      )
      let song = p.file("solo[song]")
      // A lone surrogate can't be sent as UTF-8.
      p.get("solo[text]") == Some(@utf8.decode_lossy(@utf8.encode(text))) &&
      song is Some(song) &&
      song.data == data &&
      song.filename == "a;\"b.mp3" &&
      song.content_type == "audio/mpeg"
    },
    count=2000,
  )
}

///|
test "a body cut short is refused" {
  assert_true(
    (Some(
      @web.parse_multipart(
        "multipart/form-data; boundary=B", b"--B\r\nContent-Disposition: form-data; name=\"a\"\r\n\r\nx",
      ),
    ) catch {
      _ => None
    })
    is None,
  )
  assert_true(
    (Some(@web.parse_multipart("multipart/form-data", b"")) catch { _ => None })
    is None,
  )
}

///|
test "MD5 of its own examples, and across a block" {
  let hex = (s : String) => {
    @web.md5(@utf8.encode(s)).iter().map(b => b.to_hex()).join("")
  }
  assert_eq(hex(""), "d41d8cd98f00b204e9800998ecf8427e")
  assert_eq(hex("abc"), "900150983cd24fb0d6963f7d28e17f72")
  assert_eq(hex("1234567890".repeat(8)), "57edf4a22be3c955ac49da2e2107b67a")
  // One byte short of where the length needs another block, and there.
  assert_eq(hex("a".repeat(55)), "ef1772b6dff9a122358552954ad0df65")
  assert_eq(hex("a".repeat(56)), "3b0c8ac703f828b04c6c197006d17218")
}

///|
test "parts of a file" {
  let part = (header, size) => {
    try @web.byte_range(header, size) catch {
      _ => "none"
    } noraise {
      Some((a, b)) => "\{a}-\{b}"
      None => "whole"
    }
  }
  assert_eq(part(None, 10L), "whole")
  assert_eq(part(Some("bytes=0-1"), 10L), "0-1")
  assert_eq(part(Some("bytes=4-"), 10L), "4-9")
  assert_eq(part(Some("bytes=4-99"), 10L), "4-9")
  assert_eq(part(Some("bytes=-3"), 10L), "7-9")
  assert_eq(part(Some("bytes=-99"), 10L), "0-9")
  assert_eq(part(Some("bytes=10-"), 10L), "none")
  assert_eq(part(Some("bytes=5-4"), 10L), "none")
  assert_eq(part(Some("bytes=0-1,4-5"), 10L), "whole")
  assert_eq(part(Some("lines=0-1"), 10L), "whole")
}

///|
test "passwords as Apache's htpasswd writes them" {
  // From `openssl passwd -apr1 -salt`.
  for
    known in [
      ("right", "abcdefgh", "$apr1$abcdefgh$tPMe7lknrFZeX55XJF00t0"),
      ("", "salt", "$apr1$salt$AnXM5PAEa9T4ruYbwPoUh/"),
      (
        "a longer one than sixteen, with é and ✓", "Zz./9", "$apr1$Zz./9$c3QH2.gNVOZgrzNs0ej1I0",
      ),
    ] {
    let (password, salt, hash) = known
    assert_eq(@web.apr1(password, salt), hash)
    assert_true(@web.opens("Some One:\{hash}", "Some One", password))
    assert_false(@web.opens("Some One:\{hash}", "Some One", password + "x"))
    assert_false(@web.opens("Some One:\{hash}", "Some", password))
  }
  // Nobody gets in by a line that isn't a name and a password, or one that's another kind.
  for
    line in [
      "secret", "one:", "one:secret", "one:$apr1$", "one:$apr1$salt", "one:$apr1$salt$",
      "one:{SHA}x", "",
    ] {
    assert_false(@web.opens(line, "one", "secret"))
    assert_false(@web.opens(line, "one", ""))
    assert_false(@web.opens(line, "", ""))
  }
  assert_true(@web.basic("Basic b25lOmE6Yg==") is Some(("one", "a:b")))
  assert_true(@web.basic("Bearer b25lOmE6Yg==") is None)
  assert_true(@web.basic("Basic b25l") is None)
}
