///|
test "a name's part of the address is as showcase makes it" {
  inspect(key_for("Spring Fling"), content="spring-fling")
  inspect(key_for(" The 3rd & Last -- Ball! "), content="the-3rd-last-ball")
  inspect(key_for("Gala, in the evening"), content="gala")
  inspect(key_for("Été"), content="t")
  inspect(key_for("春"), content="event")
}

///|
test "a day is one that there is" {
  inspect(day_of("2028-02-29") is Some(2028), content="true")
  for
    text in [
      "2027-02-29", "2027-13-01", "2027-1-1", "", "01/02/2027", "2027-01-0x", "+027-01-01",
    ] {
    assert_true(day_of(text) is None)
  }
}
