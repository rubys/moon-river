///|
test "a judge's offline work lands, in JavaScript" {
  @props.check_all(() => Wasm::{ db: open_memory(), }, count=1000)
}

///|
test "the order that lost scores is caught, in JavaScript" {
  assert_true(
    @props.finds_old_bug(() => Wasm::{ db: open_memory(), }, count=3000),
  )
}
