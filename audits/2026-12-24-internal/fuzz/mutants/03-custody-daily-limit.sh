# Custody releases more than the daily limit.
# Should break: caps_and_daily_limits_hold
sed -i '/int256(dailyLimitOf(asset))) revert DailyLimitExceeded/d' SvmBridgeCustody.sol
