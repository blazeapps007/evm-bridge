# Go proofs

These tests belong to [SteemVirtualMachine-EVM](https://github.com/blazeapps007/SteemVirtualMachine-EVM/tree/release/v0.0.9a) at `0d8cffa`. They are text here, because this repository has no Go module. They pass while the problem exists.

| File | Put it at |
|---|---|
| `evmbridge_oracle_test.go.txt` | `oracle/go/evmbridge/audit2_oracle_test.go` |
| `evmbridge_fuzz_test.go.txt` | `oracle/go/evmbridge/audit2_fuzz_test.go` |
| `evmbridge_protocol_test.go.txt` | `oracle/go/evmbridge/audit2_protocol_test.go` |
| `evmbridge_svm_test.go.txt` | `oracle/go/evmbridge/audit2_svm_test.go` |
| `evmbridge_upgrade_test.go.txt` | `oracle/go/evmbridge/audit2_upgrade_test.go` |
| `evmbridge_retest_test.go.txt` | `oracle/go/evmbridge/audit2_retest_test.go` |
| `chain_svm_test.go.txt` | `oracle/go/evmbridge/audit2chain/audit2_svm_chain_test.go` |
| `chain_runtime_test.go.txt` | `oracle/go/evmbridge/audit2_runtime/audit2_runtime_test.go` |
| `app_payout_test.go.txt` | `app/audit2_oracle_test.go` |
| `go_price_test.go.txt` | `oracle/go/audit2_oracle_test.go` |

The two `chain_…` files run the compiled contracts inside SteemVM's own app: run `./forge.sh build` first.
