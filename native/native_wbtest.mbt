///|
test "a judge's offline work lands, native" {
  @props.check_all(() => open(":memory:").sql, count=1000)
}

///|
test "the order that lost scores is caught, native" {
  assert_true(@props.finds_old_bug(() => open(":memory:").sql, count=3000))
}
