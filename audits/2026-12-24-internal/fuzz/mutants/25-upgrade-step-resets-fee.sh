# The step that runs after an upgrade resets a setting.
# Should break: upgrades_wait_and_change_nothing_else
sed -i 's/^    \/\/ -* accounts$/    function onUpgrade() external virtual override {\n        messengerFee = 1;\n    }\n/' SvmBridgeFees.sol
