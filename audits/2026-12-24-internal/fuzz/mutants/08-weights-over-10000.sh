# The minimum weight of 1 isn't taken from the largest member, so weights sum to more than 10000.
# Should break: weights_sum_to_10000_sorted_unique (or live_set_update: BNB refuses the set)
sed -i '/^            --out\[donor\];/d' lib/Apportion.sol
