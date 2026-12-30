extends GutTest
## Which tissue units count as being bitten, and for how long.

var watch: BiteWatch


func before_each() -> void:
	watch = BiteWatch.new()


func test_a_unit_counts_until_a_while_after_its_last_bite() -> void:
	assert_eq(watch.units(), [] as Array[int])
	watch.bitten(4)
	watch.tick(BiteWatch.HOLD - 0.1)
	assert_eq(watch.units(), [4] as Array[int])
	watch.bitten(4)
	watch.tick(BiteWatch.HOLD - 0.1)
	assert_eq(watch.units(), [4] as Array[int], "the second bite started it over")
	watch.tick(0.2)
	assert_eq(watch.units(), [] as Array[int])


func test_it_holds_from_one_bite_of_a_bacterium_to_the_next() -> void:
	assert_gt(BiteWatch.HOLD, Bacterium.ATTACK_INTERVAL)


func test_units_can_be_asked_for_by_how_long_they_have_been_bitten() -> void:
	watch.bitten(1)
	watch.tick(0.5)
	watch.bitten(2)
	watch.bitten(1)
	assert_eq(watch.units(), [1, 2] as Array[int], "in the order they were first bitten")
	assert_eq(watch.units(0.5), [1] as Array[int], "a second bite does not make the first one new")


func test_a_forgotten_unit_is_gone_at_once() -> void:
	watch.bitten(3)
	watch.forget(3)
	watch.forget(5)
	assert_eq(watch.units(), [] as Array[int])
