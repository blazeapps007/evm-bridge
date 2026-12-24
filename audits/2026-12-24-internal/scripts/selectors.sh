# BridgeProxy answers its own functions before the code behind it. So no contract may use the same 4 bytes. selectors.sh <out dir>
p=$(jq -r '.methodIdentifiers|to_entries[]|"\(.value) \(.key)"' $1/BridgeProxy.sol/BridgeProxy.json); echo "BridgeProxy:"; echo "$p"
for c in SvmBridgeHub SvmBridgeCustody SvmBridgeVotes SvmBridgeSets SvmBridgeRpcs SvmBridgeTokens SvmBridgeFees BridgeMinter BridgeVault; do
  q=$(jq -r '.methodIdentifiers|to_entries[]|"\(.value) \(.key)"' $1/$c.sol/$c.json); n=0
  for s in $(echo "$p" | cut -d' ' -f1); do echo "$q" | grep "^$s" && n=$((n+1)); done
  echo "$c: $(echo "$q" | wc -l) functions, $n shared with the proxy; repeated: $(echo "$q" | cut -d' ' -f1 | sort | uniq -d | wc -l)"
done
