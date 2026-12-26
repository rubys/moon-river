///|
test "names in lower case, as Ruby does it" {
  assert_eq(
    downcase("Élan ÑANDÚ Łódź ΑΒΓ Ж İ ß 123"),
    "élan ñandú łódź αβγ ж i\u{307} ß 123",
  )
}
