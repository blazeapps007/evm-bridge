// Command bridgetool deploys the bridge contracts to both chains and, on a
// testnet, makes the keys and sends test transfers.
//
//	bridgetool keys   <dir>                      make testnet keys and the node plan
//	bridgetool check  <dir>                      before a deployment: the deployer, the chains and the tokens. Sends nothing
//	bridgetool deploy <dir>                      the contracts on SteemVM, and the first validator set from live stake
//	bridgetool minter <dir>                      the contracts on the other chain, with that set; writes published.json,
//	                                             the entry for oracle/evmbridge/published.json in the next oracle release
//	bridgetool out    <dir> <symbol> <amount> <fee>  from SteemVM to the other chain; fee "min" pays the least
//	bridgetool back   <dir> <symbol> <amount>        from the other chain to SteemVM
//	bridgetool mock   <dir> <name> <symbol> <decimals> <amount>  a test token on the other chain, for the user
//	bridgetool code   <dir> <contract> [test]    deploy new code to vote for; "test" makes it the next release
//	bridgetool gas    <dir> <validator> <amount> [back]
//	bridgetool fund   <dir> <validator> <amount> STEEM from that validator for the user
//	bridgetool stake  <dir> <validator> <amount> give a validator more stake
//	bridgetool unstake <dir> <validator> <amount> [user]  the validator takes out some of its own stake, or the user does
//	bridgetool attack <dir>                      strangers call everything they shouldn't
//	bridgetool drill  <dir>                      a thief with 75% of the keys mints until stopped
//	bridgetool takeover <dir>                    the same thief removes the messengers and plants its own validator set
//	bridgetool show   <dir>
//	bridgetool rename <node home>                make a stopped testnet node report the testnet's chain name
//
// <dir> holds config.json, keys.json and deploy.json. The deployer's key comes
// from TESTNET_DEPLOYER_KEY and is never printed. The deployer keeps no rights.
package main

import (
	"context"
	"crypto/ecdsa"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"github.com/cometbft/cometbft/p2p"
	"github.com/cometbft/cometbft/privval"
	dbm "github.com/cosmos/cosmos-db"
	sdk "github.com/cosmos/cosmos-sdk/types"
	"github.com/ethereum/go-ethereum"
	"github.com/ethereum/go-ethereum/accounts/abi"
	"github.com/ethereum/go-ethereum/common"
	"github.com/ethereum/go-ethereum/core/types"
	"github.com/ethereum/go-ethereum/crypto"
	"github.com/ethereum/go-ethereum/ethclient"

	"steemvm/oracle/go/evmbridge"
)

// Config describes one deployment.
type Config struct {
	Mainnet       bool   `json:"mainnet"` // needed on the real chains, where only deploy and minter work
	LocalRPC      string `json:"local_rpc"`
	RemoteRPC     string `json:"remote_rpc"`
	RemoteChainID uint64 `json:"remote_chain_id"`
	RemoteName    string `json:"remote_name"`   // tokens from there are "USD Coin (BNB Chain)" on SteemVM
	RemotePrefix  string `json:"remote_prefix"` // and bnb.USDC
	// The ERC-20 form of that chain's own coin, WBNB, is called wBNB instead.
	RemoteCoin       common.Address `json:"remote_coin"`
	RemoteCoinSymbol string         `json:"remote_coin_symbol"`
	Contracts        string         `json:"contracts"` // forge's out directory
	// Public SteemVM nodes, where validators whose node is newer than the deployment find its transactions.
	PublicNodes []string `json:"public_nodes"`
	Tokens      []struct {
		ChainID    uint64         `json:"chain_id"` // its home; 0 = SteemVM
		Token      common.Address `json:"token"`    // the address there; zero = STEEM
		Name       string         `json:"name"`
		Symbol     string         `json:"symbol"`
		Decimals   uint8          `json:"decimals"`
		Cap        string         `json:"cap"` // or "none"
		DailyLimit string         `json:"daily_limit"`
		MinAmount  string         `json:"min_amount"`
		PriceFeed  string         `json:"price_feed"` // for the dollar minimum; empty = no price
		PriceRate  string         `json:"price_rate"` // the token's price is the feed's times this
	} `json:"tokens"`
	Gifts []struct { // testnet only: tokens the user gets from a holder on the copy
		Token  common.Address `json:"token"`
		From   common.Address `json:"from"`
		Amount string         `json:"amount"`
	} `json:"gifts"`
	MinUSD       string         `json:"min_usd"`     // least value of a transfer to the other chain, in dollars
	RaiseDelay   int64          `json:"raise_delay"` // seconds
	UnpauseDelay int64          `json:"unpause_delay"`
	UpgradeDelay int64          `json:"upgrade_delay"`
	SetDelay     int64          `json:"set_delay"` // from a signed validator set to its use on the other chain
	SetInterval  int64          `json:"set_interval"`
	JailGrace    int64          `json:"jail_grace_blocks"`
	MessengerMin string         `json:"messenger_min_balance"`
	MessengerFee string         `json:"messenger_fee"` // until the oracles report the real one
	BridgeFeeBps int64          `json:"bridge_fee_bps"`
	Treasury     common.Address `json:"treasury"`
	RPCs         []struct {
		Provider string `json:"provider"`
		URL      string `json:"url"`
	} `json:"rpcs"`
	Stakes []string `json:"stakes"` // testnet only
}

type keys struct {
	Validators []validatorKeys `json:"validators"`
	User       string          `json:"user"`
	Stranger   string          `json:"stranger"`
}

type validatorKeys struct {
	Name     string         `json:"name"`
	Operator string         `json:"operator"`
	Bridge   string         `json:"bridge"`
	Address  common.Address `json:"address"`
	NodeID   string         `json:"node_id"`
}

type deployment struct {
	Hub          common.Address            `json:"hub"`
	Custody      common.Address            `json:"custody"`
	TokenList    common.Address            `json:"token_list"`
	Fees         common.Address            `json:"fees"`
	Sets         common.Address            `json:"sets"`
	Rpcs         common.Address            `json:"rpcs"`
	Votes        common.Address            `json:"votes"`
	Minter       common.Address            `json:"minter"`
	Vault        common.Address            `json:"vault"`
	Tokens       []common.Address          `json:"tokens"`
	Code         map[string]common.Address `json:"code"`    // what runs behind the addresses above, when deployed
	Created      map[string]common.Hash    `json:"created"` // the transactions that made them, for `bridge verify-deployment`
	RemoteNonce  uint64                    `json:"remote_nonce"`
	Transactions []string                  `json:"transactions"`
}

var (
	ctx     = context.Background()
	staking = common.HexToAddress("0x0000000000000000000000000000000000000800")
	gov     = common.HexToAddress("0x7b5Fe22B5446f7C62Ea27B8BD71CeF94e03f3dF2")
)

func main() {
	if err := run(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "error:", err)
		os.Exit(1)
	}
}

func run(args []string) error {
	if len(args) < 2 {
		return errors.New("usage: bridgetool <keys|deploy|minter|out|back|mock|code|gas|stake|again|race|attack|drill|takeover|show> <dir> …")
	}
	sdk.GetConfig().SetBech32PrefixForAccount("steem", "steempub")
	cmd, dir, args := args[0], args[1], args[2:]
	if cmd == "rename" {
		return rename(dir)
	}
	var c Config
	if err := load(dir, "config.json", &c); err != nil {
		return err
	}
	t := &tool{dir: dir, cfg: c}
	need := map[string]int{"out": 3, "back": 2, "mock": 4, "code": 1, "gas": 2, "fund": 2, "stake": 2, "unstake": 2, "again": 1, "race": 2}[cmd]
	if len(args) < need {
		return fmt.Errorf("%s needs %d more argument(s)", cmd, need)
	}
	if cmd == "keys" {
		return t.makeKeys()
	}
	if err := t.open(cmd == "check" || cmd == "deploy" || cmd == "minter"); err != nil {
		return err
	}
	switch cmd {
	case "check":
		return t.check()
	case "deploy":
		return t.deploy()
	case "minter":
		return t.minter()
	case "out":
		return t.out(args[0], args[1], args[2])
	case "back":
		return t.back(args[0], args[1])
	case "mock":
		return t.mock(args[0], args[1], args[2], args[3])
	case "code":
		_, err := t.code(args[0], len(args) > 1 && args[1] == "test")
		return err
	case "gas":
		return t.gas(args[0], args[1], len(args) > 2)
	case "fund":
		return t.fund(args[0], args[1])
	case "stake":
		return t.stake(args[0], args[1], false, true)
	case "unstake":
		return t.stake(args[0], args[1], true, len(args) > 2 && args[2] == "user")
	case "again":
		return t.again(args[0])
	case "race":
		return t.race(args[0], args[1] == "together")
	case "attack":
		return t.attack()
	case "drill":
		return t.drill()
	case "takeover":
		return t.takeover()
	case "show":
		return t.show()
	}
	return fmt.Errorf("unknown command %q", cmd)
}

// rename drops the genesis record from a node's state database, so that the node
// reads its genesis file again. `in-place-testnet` renames the chain in the file and
// in the blocks but leaves mainnet's name in that record, and clients that ask the
// node for its chain name would sign for the wrong chain.
func rename(home string) error {
	var g struct {
		ChainID string `json:"chain_id"`
	}
	if err := load(filepath.Join(home, "config"), "genesis.json", &g); err != nil {
		return err
	}
	if !strings.Contains(g.ChainID, "-Testnet-") {
		return fmt.Errorf("%q isn't a testnet", g.ChainID)
	}
	db, err := dbm.NewGoLevelDB("state", filepath.Join(home, "data"), nil)
	if err != nil {
		return err
	}
	defer db.Close()
	if err := db.DeleteSync([]byte("genesisDoc")); err != nil {
		return err
	}
	fmt.Println(home, "is", g.ChainID)
	return nil
}

func load(dir, name string, v any) error {
	b, err := os.ReadFile(filepath.Join(dir, name))
	if err != nil {
		return err
	}
	return json.Unmarshal(b, v)
}

func save(dir, name string, v any) error {
	b, err := json.MarshalIndent(v, "", "  ")
	if err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dir, name), append(b, '\n'), 0o600)
}

func units(s string) *big.Int {
	v, err := evmbridge.ParseUnits(s)
	if err != nil {
		panic(err)
	}
	return v
}

// ------------------------------------------------------------------ keys

func newKey() (string, common.Address) {
	k, err := crypto.GenerateKey()
	if err != nil {
		panic(err)
	}
	return hex.EncodeToString(crypto.FromECDSA(k)), crypto.PubkeyToAddress(k.PublicKey)
}

func bech(a common.Address) string { return sdk.AccAddress(a[:]).String() }

// makeKeys writes each validator's keys and node identity, and the plan for
// `steemvmd in-place-testnet`.
func (t *tool) makeKeys() error {
	if _, err := os.Stat(filepath.Join(t.dir, "keys.json")); err == nil {
		return errors.New("keys.json exists already")
	}
	deployer, err := deployerKey()
	if err != nil {
		return err
	}
	type val struct {
		Moniker string `json:"moniker"`
		Address string `json:"address"`
		PubKey  string `json:"pubkey"`
		Stake   string `json:"stake"`
	}
	type acc struct {
		Address string `json:"address"`
		Coins   string `json:"coins"`
	}
	type gift struct {
		Token  common.Address `json:"token"`
		From   common.Address `json:"from"`
		To     common.Address `json:"to"`
		Amount string         `json:"amount"`
	}
	plan := struct {
		Validators []val  `json:"validators"`
		Accounts   []acc  `json:"accounts"`
		Tokens     []gift `json:"tokens"`
	}{}
	coins := func(steem, sbd string) string {
		if sbd == "0" {
			return units(steem).String() + "asteem"
		}
		return units(sbd).String() + "asbd," + units(steem).String() + "asteem"
	}
	var k keys
	var peers []string
	for i, stake := range t.cfg.Stakes {
		name := fmt.Sprintf("bridgeval%d", i+1)
		home := filepath.Join(t.dir, fmt.Sprintf("node%d", i+1))
		if err := os.MkdirAll(home, 0o700); err != nil {
			return err
		}
		pv := privval.GenFilePV(filepath.Join(home, "priv_validator_key.json"), filepath.Join(home, "priv_validator_state.json"))
		pv.Save()
		nk, err := p2p.LoadOrGenNodeKey(filepath.Join(home, "node_key.json"))
		if err != nil {
			return err
		}
		pub, err := pv.GetPubKey()
		if err != nil {
			return err
		}
		v := validatorKeys{Name: name, NodeID: string(nk.ID())}
		var bridge common.Address
		v.Operator, v.Address = newKey()
		v.Bridge, bridge = newKey()
		k.Validators = append(k.Validators, v)
		peers = append(peers, fmt.Sprintf("%s@node%d:26656", v.NodeID, i+1))
		plan.Validators = append(plan.Validators, val{name, bech(v.Address), base64.StdEncoding.EncodeToString(pub.Bytes()), units(stake).String()})
		plan.Accounts = append(plan.Accounts, acc{bech(v.Address), coins("1000", "0")}, acc{bech(bridge), coins("10", "0")})
		env := fmt.Sprintf("ORACLE_PRIVATE_KEY=%s\nORACLE_BRIDGE_KEY=%s\nORACLE_NODE_EVM_RPC=http://node%d:8545\n", v.Operator, v.Bridge, i+1)
		if err := os.WriteFile(filepath.Join(t.dir, fmt.Sprintf("oracle%d.env", i+1)), []byte(env), 0o600); err != nil {
			return err
		}
	}
	var user common.Address
	k.User, user = newKey()
	stranger := common.Address{}
	k.Stranger, stranger = newKey()
	plan.Accounts = append(plan.Accounts, acc{bech(user), coins("100000", "1000")}, acc{bech(stranger), coins("1000", "10")},
		acc{bech(crypto.PubkeyToAddress(deployer.PublicKey)), coins("100000", "0")})
	for _, g := range t.cfg.Gifts {
		plan.Tokens = append(plan.Tokens, gift{g.Token, g.From, user, units(g.Amount).String()})
	}
	if err := save(t.dir, "plan.json", plan); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(t.dir, "peers"), []byte(strings.Join(peers, ",")), 0o600); err != nil {
		return err
	}
	fmt.Println("operator of the first validator:", sdk.MustBech32ifyAddressBytes("steemvaloper", k.Validators[0].Address[:]))
	if err := os.WriteFile(filepath.Join(t.dir, "valoper1"), []byte(sdk.MustBech32ifyAddressBytes("steemvaloper", k.Validators[0].Address[:])), 0o600); err != nil {
		return err
	}
	return save(t.dir, "keys.json", k)
}

func deployerKey() (*ecdsa.PrivateKey, error) {
	k, err := crypto.HexToECDSA(strings.TrimPrefix(strings.TrimSpace(os.Getenv("TESTNET_DEPLOYER_KEY")), "0x"))
	if err != nil {
		return nil, errors.New("TESTNET_DEPLOYER_KEY is missing or not a private key")
	}
	return k, nil
}

func (t *tool) deployer() (*ecdsa.PrivateKey, error) {
	if !t.cfg.Mainnet {
		return deployerKey()
	}
	// An account made for this and nothing else, from a file only its owner can read.
	b, err := os.ReadFile(os.Getenv("DEPLOYER_KEY_FILE"))
	if err != nil {
		return nil, errors.New("DEPLOYER_KEY_FILE must name a file with the private key of an account made for this deployment")
	}
	k, err := crypto.HexToECDSA(strings.TrimPrefix(strings.TrimSpace(string(b)), "0x"))
	if err != nil {
		return nil, errors.New("DEPLOYER_KEY_FILE holds no private key")
	}
	return k, nil
}

// ---------------------------------------------------------------- transactions

type chain struct {
	c    *ethclient.Client
	id   *big.Int
	name string
}

func dial(name, url string) (chain, error) {
	c, err := ethclient.Dial(url)
	if err != nil {
		return chain{}, err
	}
	id, err := c.ChainID(ctx)
	return chain{c, id, name}, err
}

func (c chain) send(key *ecdsa.PrivateKey, to *common.Address, value *big.Int, data []byte) (*types.Receipt, error) {
	return c.sendNoted(key, to, value, data, func(*types.Transaction) error { return nil })
}

// sendNoted shows the signed transaction to note before it goes out, which can stop it.
func (c chain) sendNoted(key *ecdsa.PrivateKey, to *common.Address, value *big.Int, data []byte, note func(*types.Transaction) error) (*types.Receipt, error) {
	from := crypto.PubkeyToAddress(key.PublicKey)
	gas, err := c.c.EstimateGas(ctx, ethereum.CallMsg{From: from, To: to, Value: value, Data: data})
	if err != nil {
		return nil, reason(err)
	}
	price, err := c.c.SuggestGasPrice(ctx)
	if err != nil {
		return nil, err
	}
	price.Mul(price, big.NewInt(5)).Div(price, big.NewInt(4))
	nonce, err := c.c.PendingNonceAt(ctx, from)
	if err != nil {
		return nil, err
	}
	tx, err := types.SignNewTx(key, types.LatestSignerForChainID(c.id), &types.LegacyTx{
		Nonce: nonce, GasPrice: price, Gas: max(gas, min(gas+gas/5, 1<<24)), To: to, Value: value, Data: data,
	})
	if err != nil {
		return nil, err
	}
	if err := note(tx); err != nil {
		return nil, err
	}
	if err := c.c.SendTransaction(ctx, tx); err != nil {
		return nil, err
	}
	for i := 0; i < 180; i++ {
		if r, err := c.c.TransactionReceipt(ctx, tx.Hash()); err == nil {
			if r.Status != 1 {
				return r, fmt.Errorf("%s: transaction %s failed", c.name, tx.Hash())
			}
			fmt.Printf("%s tx %s, block %s, gas %d\n", c.name, tx.Hash(), r.BlockNumber, r.GasUsed)
			return r, nil
		}
		time.Sleep(time.Second)
	}
	return nil, fmt.Errorf("%s: transaction %s isn't mined yet, but still may be: run the same command again later", c.name, tx.Hash())
}

func reason(err error) error {
	if de, ok := err.(interface{ ErrorData() any }); ok && de.ErrorData() != nil {
		return fmt.Errorf("%w (%s)", err, evmbridge.ErrorName(err))
	}
	return err
}

type tool struct {
	dir           string
	cfg           Config
	keys          keys
	dep           deployment
	local, remote chain
}

func (t *tool) open(deploying bool) error {
	if t.cfg.Mainnet && !deploying {
		return errors.New("this only works on a testnet")
	}
	if err := load(t.dir, "keys.json", &t.keys); err != nil && !t.cfg.Mainnet {
		return err
	}
	if err := load(t.dir, "deploy.json", &t.dep); err != nil && !os.IsNotExist(err) {
		return err
	}
	var err error
	if t.local, err = dial("steemvm", t.cfg.LocalRPC); err != nil {
		return err
	}
	if t.remote, err = dial("remote", t.cfg.RemoteRPC); err != nil {
		return err
	}
	// A rehearsal runs against a local copy of BNB Chain, which has the same chain ID. Only such a copy knows this call.
	copied := !t.cfg.Mainnet && t.remote.c.Client().CallContext(ctx, new(json.RawMessage), "anvil_nodeInfo") == nil
	if (t.local.id.Uint64() == 81630) != t.cfg.Mainnet || (t.remote.id.Uint64() == 56 && !copied) != t.cfg.Mainnet || t.remote.id.Uint64() != t.cfg.RemoteChainID {
		return fmt.Errorf("wrong chains: %s and %s", t.local.id, t.remote.id)
	}
	return nil
}

type artifact struct {
	ABI      abi.ABI
	Bytecode []byte // creates the contract
}

func (t *tool) artifact(file, name string) (artifact, error) {
	b, err := os.ReadFile(filepath.Join(t.cfg.Contracts, file+".sol", name+".json"))
	if err != nil {
		return artifact{}, err
	}
	var raw struct {
		ABI      abi.ABI `json:"abi"`
		Bytecode struct {
			Object string `json:"object"`
		} `json:"bytecode"`
	}
	if err := json.Unmarshal(b, &raw); err != nil {
		return artifact{}, err
	}
	return artifact{raw.ABI, common.FromHex(raw.Bytecode.Object)}, nil
}

// names are the contracts by the name operators use.
var names = map[string]string{
	"hub": "SvmBridgeHub", "custody": "SvmBridgeCustody", "votes": "SvmBridgeVotes", "sets": "SvmBridgeSets", "rpcs": "SvmBridgeRpcs",
	"tokens": "SvmBridgeTokens", "fees": "SvmBridgeFees", "minter": "BridgeMinter", "vault": "BridgeVault",
}

// proxy deploys the fixed address in front of a contract's code and sets it up in the
// same transaction, so nobody can come first. On SteemVM, gov can change the code too.
func (t *tool) proxy(c chain, dk *ecdsa.PrivateKey, name string, want, upgrader common.Address, args ...any) error {
	a, err := t.artifact(names[name], names[name])
	if err != nil {
		return err
	}
	in, err := a.ABI.Pack("init", args...)
	if err != nil {
		return fmt.Errorf("%s: %w", name, err)
	}
	by := common.Address{}
	if c.name == t.local.name {
		by = gov
	}
	return t.create(c, dk, name, "BridgeProxy", want, t.dep.Code[name], upgrader, by, in)
}

// codes deploys the code of several contracts.
func (t *tool) codes(c chain, dk *ecdsa.PrivateKey, list ...string) error {
	if t.dep.Code == nil {
		t.dep.Code = map[string]common.Address{}
	}
	me := crypto.PubkeyToAddress(dk.PublicKey)
	for _, name := range list {
		if t.dep.Code[name] == (common.Address{}) {
			n, err := c.c.PendingNonceAt(ctx, me)
			if err != nil {
				return err
			}
			t.dep.Code[name] = crypto.CreateAddress(me, n)
		}
		if err := t.create(c, dk, name+" code", names[name], t.dep.Code[name]); err != nil {
			return err
		}
	}
	return nil
}

// code deploys new code for an upgrade. It does nothing until validators vote
// `bridge upgrade <contract> <address>` and the wait is over. A contract only takes the
// release after its own, so for a rehearsal "test" deploys the current code as that next
// one (test/Releases.sol).
func (t *tool) code(name string, test bool) (at common.Address, err error) {
	dk, err := deployerKey()
	if err != nil {
		return at, err
	}
	if names[name] == "" {
		return at, fmt.Errorf("no contract is called %q", name)
	}
	c, d := t.local, t.dep
	if name == "minter" || name == "vault" {
		c = t.remote
	}
	a, err := t.artifact(names[name], names[name])
	if err != nil {
		return at, err
	}
	deploy := a.Bytecode
	if test {
		target := map[string]common.Address{"hub": d.Hub, "custody": d.Custody, "votes": d.Votes, "sets": d.Sets, "rpcs": d.Rpcs,
			"tokens": d.TokenList, "fees": d.Fees, "minter": d.Minter, "vault": d.Vault}[name]
		in, err := a.ABI.Pack("bridgeRelease")
		if err != nil {
			return at, err
		}
		now, err := c.c.CallContract(ctx, ethereum.CallMsg{To: &target, Data: in}, nil)
		if err != nil {
			return at, err
		}
		if a, err = t.artifact("Releases", strings.ToUpper(name[:1])+name[1:]+"Release"); err != nil {
			return at, err
		}
		next := new(big.Int).Add(new(big.Int).SetBytes(now), big.NewInt(1))
		if in, err = a.ABI.Pack("", next); err != nil {
			return at, err
		}
		deploy = append(a.Bytecode, in...)
		fmt.Printf("release %s of the %s\n", next, name)
	}
	r, err := c.send(dk, nil, nil, deploy)
	if err != nil {
		return at, err
	}
	fmt.Printf("%s code %s\n", name, r.ContractAddress)
	return r.ContractAddress, nil
}

// create makes one contract at the address worked out for it. What it does is saved
// before the transaction goes out, so running the same command again after a failure goes
// on where it stopped.
func (t *tool) create(c chain, key *ecdsa.PrivateKey, what, name string, want common.Address, args ...any) error {
	if there, err := c.c.CodeAt(ctx, want, nil); err != nil {
		return err
	} else if len(there) > 0 {
		fmt.Printf("%s: %s is there already\n", what, want)
		return nil
	}
	a, err := t.artifact(name, name)
	if err != nil {
		return err
	}
	in, err := a.ABI.Pack("", args...)
	if err != nil {
		return err
	}
	r, err := c.sendNoted(key, nil, nil, append(a.Bytecode, in...), func(tx *types.Transaction) error {
		if at := crypto.CreateAddress(crypto.PubkeyToAddress(key.PublicKey), tx.Nonce()); at != want {
			return fmt.Errorf("it would land at %s instead of %s: the deployer sent something else, or a transaction still waits. "+
				"If nothing waits, start over with an empty deploy.json", at, want)
		}
		if t.dep.Created == nil {
			t.dep.Created = map[string]common.Hash{}
		}
		t.dep.Created[what] = tx.Hash()
		t.dep.Transactions = append(t.dep.Transactions, fmt.Sprintf("%s %s", what, tx.Hash()))
		return save(t.dir, "deploy.json", t.dep)
	})
	if err != nil {
		return fmt.Errorf("%s: %w", what, err)
	}
	if r.ContractAddress != want {
		return fmt.Errorf("%s landed at %s, expected %s", what, r.ContractAddress, want)
	}
	fmt.Printf("%s %s\n", what, want)
	return nil
}

// remoteNames is SvmBridgeTokens.RemoteNames.
type remoteNames struct {
	Chain, Prefix string
	Coin          common.Address
	CoinSymbol    string
}

// firstTokens is the list both chains start with.
func (t *tool) firstTokens() []evmbridge.Token {
	var out []evmbridge.Token
	for _, x := range t.cfg.Tokens {
		amount := func(s string) *big.Int {
			v, err := evmbridge.ParseLimitOf(s, x.Decimals)
			if err != nil {
				panic(err)
			}
			return v
		}
		home := x.ChainID
		if home == 0 {
			home = t.local.id.Uint64()
		}
		out = append(out, evmbridge.Token{
			ChainId: home, Token: x.Token, Decimals: x.Decimals, Name: x.Name, Symbol: x.Symbol,
			Cap: amount(x.Cap), DailyLimit: amount(x.DailyLimit), MinAmount: amount(x.MinAmount),
		})
	}
	return out
}

// checkRemoteTokens compares the list with what the tokens on the other chain say about
// themselves. Their names on SteemVM can't be changed later.
func (t *tool) checkRemoteTokens(list []evmbridge.Token) error {
	for _, x := range list {
		if x.ChainId == t.local.id.Uint64() {
			continue
		}
		if x.ChainId != t.remote.id.Uint64() || t.cfg.RemoteName == "" || t.cfg.RemotePrefix == "" {
			return fmt.Errorf("%s is from chain %d: set remote_name and remote_prefix, and use tokens from SteemVM or chain %s", x.Symbol, x.ChainId, t.remote.id)
		}
		want := t.cfg.RemotePrefix + "." + x.Symbol
		if x.Token == t.cfg.RemoteCoin {
			want = t.cfg.RemoteCoinSymbol
		}
		if x.Label() != want {
			return fmt.Errorf("SteemVM would call it %s, but the oracle prints %s", want, x.Label())
		}
		for method, want := range map[string]any{"name": x.Name, "symbol": x.Symbol, "decimals": x.Decimals} {
			in, _ := evmbridge.TokenABI().Pack(method)
			out, err := t.remote.c.CallContract(ctx, ethereum.CallMsg{To: &x.Token, Data: in}, nil)
			if err != nil {
				return fmt.Errorf("%s: %w", x.Token, err)
			}
			got, err := evmbridge.TokenABI().Unpack(method, out)
			if err != nil || got[0] != want {
				return fmt.Errorf("%s on chain %d has the %s %v, not %v (%v)", x.Token, x.ChainId, method, got, want, err)
			}
		}
	}
	return nil
}

type priceRule struct {
	Feed [32]byte
	Rate *big.Int
}

func (t *tool) priceRules() []priceRule {
	var out []priceRule
	for _, x := range t.cfg.Tokens {
		r := priceRule{Rate: new(big.Int)}
		copy(r.Feed[:], x.PriceFeed)
		if x.PriceRate != "" {
			r.Rate = units(x.PriceRate)
		}
		out = append(out, r)
	}
	return out
}

// What a deployment costs, with room to spare: about 29 million gas on SteemVM and 11 million on BNB Chain.
const (
	localGas  = 45_000_000
	remoteGas = 16_000_000
)

// check looks at everything a deployment needs, and sends nothing.
func (t *tool) check() error {
	dk, err := t.deployer()
	if err != nil {
		return err
	}
	me := crypto.PubkeyToAddress(dk.PublicKey)
	fmt.Println("deployer", me, "=", sdk.MustBech32ifyAddressBytes("steem", me[:]))
	var bad []string
	nonces := map[string]uint64{}
	for _, x := range []struct {
		c    chain
		gas  int64
		coin string
	}{{t.local, localGas, "STEEM"}, {t.remote, remoteGas, "BNB"}} {
		has, err := x.c.c.BalanceAt(ctx, me, nil)
		if err != nil {
			return err
		}
		price, err := x.c.c.SuggestGasPrice(ctx)
		if err != nil {
			return err
		}
		need := new(big.Int).Mul(price, big.NewInt(x.gas*5/4))
		mined, err := x.c.c.NonceAt(ctx, me, nil)
		if err != nil {
			return err
		}
		waiting, err := x.c.c.PendingNonceAt(ctx, me)
		if err != nil {
			return err
		}
		nonces[x.c.name] = waiting
		fmt.Printf("chain %s: has %s %s, needs at most %s. Transactions so far: %d\n", x.c.id, evmbridge.Units(has), x.coin, evmbridge.Units(need), mined)
		if has.Cmp(need) < 0 {
			bad = append(bad, "not enough "+x.coin)
		}
		if waiting != mined {
			bad = append(bad, fmt.Sprintf("a transaction still waits on chain %s", x.c.id))
		}
	}
	if err := t.checkRemoteTokens(t.firstTokens()); err != nil {
		bad = append(bad, err.Error())
	}
	for i, x := range t.firstTokens() {
		fmt.Printf("token %d: %s of chain %d at %s\n", i, x.Label(), x.ChainId, x.Token)
	}
	fmt.Printf("treasury %s, bridge fee %d of 10,000, transfers to the other chain from $%s\n", t.cfg.Treasury, t.cfg.BridgeFeeBps, t.cfg.MinUSD)
	fmt.Printf("waits in seconds: raise a limit, unpause, upgrade, new validators: %v\n", t.delays())
	if t.dep.Hub != (common.Address{}) {
		fmt.Println("deploy.json already has a hub at", t.dep.Hub)
	}
	// An account that a program uses, like a validator's operator, would shift the addresses.
	time.Sleep(20 * time.Second)
	for _, c := range []chain{t.local, t.remote} {
		if n, err := c.c.PendingNonceAt(ctx, me); err != nil || n != nonces[c.name] {
			bad = append(bad, fmt.Sprintf("something else sends from this account on chain %s (%v)", c.id, err))
		}
	}
	if len(bad) > 0 {
		return errors.New("not ready: " + strings.Join(bad, "; "))
	}
	fmt.Println("ready to deploy")
	return nil
}

// deploy puts the seven contracts on SteemVM: first their code, then the addresses
// everyone uses. Each needs the others' addresses, and the other chain's, so all are
// worked out first.
func (t *tool) deploy() error {
	dk, err := t.deployer()
	if err != nil {
		return err
	}
	me := crypto.PubkeyToAddress(dk.PublicKey)
	if t.dep.Minter == (common.Address{}) {
		if t.dep.RemoteNonce, err = t.remote.c.PendingNonceAt(ctx, me); err != nil {
			return err
		}
	}
	// On the other chain: two codes, then the vault and the minter.
	t.dep.Vault, t.dep.Minter = crypto.CreateAddress(me, t.dep.RemoteNonce+2), crypto.CreateAddress(me, t.dep.RemoteNonce+3)
	if err := t.codes(t.local, dk, "custody", "tokens", "fees", "sets", "rpcs", "votes", "hub"); err != nil {
		return err
	}
	d := &t.dep
	if d.Hub == (common.Address{}) {
		n, err := t.local.c.PendingNonceAt(ctx, me)
		if err != nil {
			return err
		}
		for i, a := range []*common.Address{&d.Custody, &d.TokenList, &d.Fees, &d.Sets, &d.Rpcs, &d.Votes, &d.Hub} {
			*a = crypto.CreateAddress(me, n+uint64(i)) //nolint:gosec // small
		}
	}
	d.Tokens = nil
	first := t.firstTokens()
	if err := t.checkRemoteTokens(first); err != nil {
		return err
	}
	var addrs []common.Address
	var caps, limits []*big.Int
	var wrapped []bool
	made := uint64(0)
	for _, x := range first {
		at, away := x.Token, x.ChainId != t.local.id.Uint64()
		if away { // the token list creates these, one after the other
			made++
			at = crypto.CreateAddress(d.TokenList, made)
			fmt.Printf("%s will be %s on SteemVM\n", x.Label(), at)
		}
		addrs, caps, limits, wrapped = append(addrs, at), append(caps, x.Cap), append(limits, x.DailyLimit), append(wrapped, away)
	}
	if err := t.proxy(t.local, dk, "custody", d.Custody, d.Hub, d.Hub, gov, big.NewInt(t.cfg.RaiseDelay), addrs, caps, limits, wrapped); err != nil {
		return err
	}
	if err := t.proxy(t.local, dk, "tokens", d.TokenList, d.Hub, d.Hub, d.Custody, t.cfg.RemoteChainID, d.Vault, first,
		t.priceRules(), units(t.cfg.MinUSD), remoteNames{t.cfg.RemoteName, t.cfg.RemotePrefix, t.cfg.RemoteCoin, t.cfg.RemoteCoinSymbol}); err != nil {
		return err
	}
	tokens := evmbridge.TokensABI()
	for i, x := range first {
		if x.ChainId != t.local.id.Uint64() {
			d.Tokens = append(d.Tokens, x.Token)
			continue
		}
		in, _ := tokens.Pack("wrappedAt", uint32(i)) //nolint:gosec // small
		out, err := t.local.c.CallContract(ctx, ethereum.CallMsg{To: &d.TokenList, Data: in}, nil)
		if err != nil {
			return err
		}
		d.Tokens = append(d.Tokens, common.BytesToAddress(out))
		fmt.Printf("w%s will be %s\n", x.Symbol, d.Tokens[i])
	}
	if err := t.proxy(t.local, dk, "fees", d.Fees, d.Hub, d.Hub, t.cfg.Treasury, big.NewInt(t.cfg.BridgeFeeBps), units(t.cfg.MessengerFee)); err != nil {
		return err
	}
	if err := t.proxy(t.local, dk, "sets", d.Sets, d.Hub, d.Hub, big.NewInt(t.cfg.JailGrace)); err != nil {
		return err
	}
	var rpcs []evmbridge.RPC
	for _, r := range t.cfg.RPCs {
		rpcs = append(rpcs, evmbridge.RPC{Provider: r.Provider, Url: r.URL, Active: true})
	}
	if err := t.proxy(t.local, dk, "rpcs", d.Rpcs, d.Hub, d.Hub, rpcs); err != nil {
		return err
	}
	if err := t.proxy(t.local, dk, "votes", d.Votes, d.Hub, d.Hub, d.Custody, d.Sets, d.Rpcs, d.TokenList,
		big.NewInt(t.cfg.RaiseDelay), big.NewInt(t.cfg.UpgradeDelay)); err != nil {
		return err
	}
	if err := t.proxy(t.local, dk, "hub", d.Hub, common.Address{}, struct {
		Custody, Sets, Rpcs, Tokens, FeeBook, Votes, Gov common.Address
		RemoteChainId                                    uint64 //nolint:revive,staticcheck // ABI name
		Minter                                           common.Address
		UnpauseDelay, SetInterval, MessengerMinBalance   *big.Int
	}{
		d.Custody, d.Sets, d.Rpcs, d.TokenList, d.Fees, d.Votes, gov, t.cfg.RemoteChainID, d.Minter,
		big.NewInt(t.cfg.UnpauseDelay), big.NewInt(t.cfg.SetInterval), units(t.cfg.MessengerMin),
	}); err != nil {
		return err
	}
	if err := save(t.dir, "deploy.json", t.dep); err != nil {
		return err
	}
	_, err = t.start(dk)
	return err
}

// start makes the first validator set: everybody's stake now. No validator has to do
// anything for it, and the bridge stays paused until they vote.
func (t *tool) start(dk *ecdsa.PrivateKey) (*evmbridge.View, error) {
	h, err := t.hub(dk)
	if err != nil {
		return nil, err
	}
	v, err := h.View(ctx)
	if err != nil || v.Active.Nonce != 0 {
		return v, err
	}
	hubABI := evmbridge.HubABI()
	data, _ := hubABI.Pack("start")
	if _, err := t.local.send(dk, &t.dep.Hub, nil, data); err != nil {
		return nil, fmt.Errorf("start: %w", err)
	}
	if v, err = h.View(ctx); err != nil {
		return nil, err
	}
	fmt.Printf("validator set 1, from the stake at block %d:\n", v.Active.Height)
	for i, op := range v.Active.Operators {
		fmt.Printf("  %s  %5d\n", op, v.Active.Weights[i])
	}
	return v, nil
}

// publish writes what the oracle release has to know about this bridge.
func (t *tool) publish() error {
	d := evmbridge.Deployment{Hub: t.dep.Hub, Created: map[string]common.Hash{}, Nodes: t.cfg.PublicNodes}
	for name := range names {
		h, ok := t.dep.Created[name]
		if !ok {
			return fmt.Errorf("deploy.json doesn't have the transaction that created the %s", name)
		}
		d.Created[name] = h
	}
	return save(t.dir, "published.json", map[string]evmbridge.Deployment{t.local.id.String(): d})
}

func key(hexKey string) *ecdsa.PrivateKey {
	k, err := crypto.HexToECDSA(hexKey)
	if err != nil {
		panic("bad key in keys.json")
	}
	return k
}

func (t *tool) hub(k *ecdsa.PrivateKey) (*evmbridge.Hub, error) {
	return evmbridge.OpenHub(ctx, t.cfg.LocalRPC, t.dep.Hub, k)
}

func (t *tool) delays() [4]*big.Int {
	return [4]*big.Int{big.NewInt(t.cfg.RaiseDelay), big.NewInt(t.cfg.UnpauseDelay), big.NewInt(t.cfg.UpgradeDelay), big.NewInt(t.cfg.SetDelay)}
}

// minter deploys the other chain's contracts with exactly the hub's validator set.
func (t *tool) minter() error {
	dk, err := t.deployer()
	if err != nil {
		return err
	}
	if t.dep.Hub == (common.Address{}) {
		return errors.New("deploy comes first")
	}
	v, err := t.start(dk) // if `deploy` stopped before that
	if err != nil {
		return err
	}
	if err := t.codes(t.remote, dk, "minter", "vault"); err != nil {
		return err
	}
	if err := t.proxy(t.remote, dk, "vault", t.dep.Vault, t.dep.Minter, t.dep.Minter); err != nil {
		return err
	}
	if err := t.proxy(t.remote, dk, "minter", t.dep.Minter, common.Address{},
		evmbridge.ValidatorSet{Nonce: v.Active.Nonce, Signers: v.Active.Signers, Weights: v.Active.Weights},
		t.dep.Vault, t.dep.Hub, t.dep.Custody, t.local.id.Uint64(), t.firstTokens(), t.delays()); err != nil {
		return err
	}
	for _, a := range t.dep.Tokens {
		if code, err := t.remote.c.CodeAt(ctx, a, nil); err != nil || len(code) == 0 {
			return fmt.Errorf("nothing at %s, where SteemVM expects a contract (%v)", a, err)
		}
	}
	if err := save(t.dir, "deploy.json", t.dep); err != nil {
		return err
	}
	return t.publish()
}

// ------------------------------------------------------------------ transfers

// token finds a listed token by its symbol.
func (t *tool) token(symbol string) (uint32, evmbridge.TokenRow, error) {
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return 0, evmbridge.TokenRow{}, err
	}
	list, err := h.Listed(ctx)
	if err != nil {
		return 0, evmbridge.TokenRow{}, err
	}
	for id, x := range list {
		if strings.EqualFold(x.Info.Symbol, symbol) || strings.EqualFold(x.Info.Label(), symbol) {
			return id, x, nil
		}
	}
	return 0, evmbridge.TokenRow{}, fmt.Errorf("%q isn't listed", symbol)
}

func (t *tool) out(symbol, amount, fee string) error {
	id, x, err := t.token(symbol)
	if err != nil {
		return err
	}
	v, err := evmbridge.ParseUnitsOf(amount, x.Info.Decimals)
	if err != nil {
		return err
	}
	k := key(t.keys.User)
	me := crypto.PubkeyToAddress(k.PublicKey)
	pay, err := t.messengerFee(fee)
	if err != nil {
		return err
	}
	value := new(big.Int).Set(pay)
	if x.SvmToken == (common.Address{}) {
		value.Add(value, v)
	} else if x.Info.ChainId == t.local.id.Uint64() { // wrapped tokens need no approval
		data, _ := evmbridge.TokenABI().Pack("approve", t.dep.Custody, v)
		if _, err := t.local.send(k, &x.SvmToken, nil, data); err != nil {
			return err
		}
	}
	data, _ := evmbridge.HubABI().Pack("bridgeOut", id, me, v, pay)
	_, err = t.local.send(k, &t.dep.Hub, value, data)
	return err
}

// messengerFee reads an amount, or asks the fee book for the least that's needed.
func (t *tool) messengerFee(fee string) (*big.Int, error) {
	if fee != "min" {
		return units(fee), nil
	}
	book, _, err := t.fees()
	if err != nil {
		return nil, err
	}
	data, _ := evmbridge.FeesABI().Pack("messengerFee")
	out, err := t.local.c.CallContract(ctx, ethereum.CallMsg{To: &book, Data: data}, nil)
	return new(big.Int).SetBytes(out), err
}

// fees finds the fee book and the treasury.
func (t *tool) fees() (book, treasury common.Address, err error) {
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return
	}
	data, _ := evmbridge.FeesABI().Pack("treasury")
	out, err := t.local.c.CallContract(ctx, ethereum.CallMsg{To: &h.Fees, Data: data}, nil)
	return h.Fees, common.BytesToAddress(out), err
}

func (t *tool) back(symbol, amount string) error {
	id, x, err := t.token(symbol)
	if err != nil {
		return err
	}
	v, err := evmbridge.ParseUnitsOf(amount, x.Info.Decimals)
	if err != nil {
		return err
	}
	k := key(t.keys.User)
	method := "returnTokens"
	if x.Info.ChainId == t.cfg.RemoteChainID {
		method = "depositTokens"
		data, _ := evmbridge.TokenABI().Pack("approve", t.dep.Vault, v)
		if _, err := t.remote.send(k, &x.RemoteToken, nil, data); err != nil {
			return err
		}
	}
	data, _ := evmbridge.MinterABI().Pack(method, id, v, crypto.PubkeyToAddress(k.PublicKey))
	_, err = t.remote.send(k, &t.dep.Minter, nil, data)
	return err
}

// mock deploys an ordinary token on the other chain, standing in for one like
// USDT, and gives the user some.
func (t *tool) mock(name, symbol, decimals, amount string) error {
	dk, err := deployerKey()
	if err != nil {
		return err
	}
	d, err := strconv.ParseUint(decimals, 10, 8)
	if err != nil {
		return err
	}
	v, err := evmbridge.ParseUnitsOf(amount, uint8(d))
	if err != nil {
		return err
	}
	a, err := t.artifact("Base.t", "MockToken")
	if err != nil {
		return err
	}
	in, err := a.ABI.Pack("", name, symbol, uint8(d))
	if err != nil {
		return err
	}
	r, err := t.remote.send(dk, nil, nil, append(a.Bytecode, in...))
	if err != nil {
		return err
	}
	data, _ := a.ABI.Pack("mint", crypto.PubkeyToAddress(key(t.keys.User).PublicKey), v)
	if _, err := t.remote.send(dk, &r.ContractAddress, nil, data); err != nil {
		return err
	}
	fmt.Printf("%s %s\n", symbol, r.ContractAddress)
	return nil
}

func (t *tool) account(name string) (*ecdsa.PrivateKey, error) {
	if name == "user" {
		return key(t.keys.User), nil
	}
	if name == "stranger" {
		return key(t.keys.Stranger), nil
	}
	for _, v := range t.keys.Validators {
		if v.Name == name {
			return key(v.Operator), nil
		}
	}
	return nil, fmt.Errorf("no account %q", name)
}

// gas sends the other chain's gas coin from the deployer, or back to it.
func (t *tool) gas(name, amount string, back bool) error {
	dk, err := deployerKey()
	if err != nil {
		return err
	}
	k, err := t.account(name)
	if err != nil {
		return err
	}
	if back {
		dk, k = k, dk
	}
	to := crypto.PubkeyToAddress(k.PublicKey)
	_, err = t.remote.send(dk, &to, units(amount), nil)
	return err
}

// fund gives the user some of a validator's STEEM.
func (t *tool) fund(name, amount string) error {
	k, err := t.account(name)
	if err != nil {
		return err
	}
	to := crypto.PubkeyToAddress(key(t.keys.User).PublicKey)
	_, err = t.local.send(k, &to, units(amount), nil)
	return err
}

const stakingABI = `[{"type":"function","name":"delegate","inputs":[{"name":"d","type":"address"},{"name":"v","type":"string"},{"name":"a","type":"uint256"}],"outputs":[{"type":"bool"}],"stateMutability":"nonpayable"},{"type":"function","name":"undelegate","inputs":[{"name":"d","type":"address"},{"name":"v","type":"string"},{"name":"a","type":"uint256"}],"outputs":[{"type":"int64"}],"stateMutability":"nonpayable"}]`

// stake adds to a validator's stake. With take, it goes the other way. The stake is the user's, or the operator's own.
func (t *tool) stake(name, amount string, take, user bool) error {
	for _, v := range t.keys.Validators {
		if v.Name != name {
			continue
		}
		a, _ := abi.JSON(strings.NewReader(stakingABI))
		k, method := key(t.keys.User), "delegate"
		if take {
			method = "undelegate"
		}
		if !user {
			k = key(v.Operator)
		}
		data, err := a.Pack(method, crypto.PubkeyToAddress(k.PublicKey), sdk.MustBech32ifyAddressBytes("steemvaloper", v.Address[:]), units(amount))
		if err != nil {
			return err
		}
		_, err = t.local.send(k, &staking, nil, data)
		return err
	}
	return fmt.Errorf("no validator %q", name)
}

// --------------------------------------------------------------------- checks

// attack calls every guarded function as a stranger and wants a refusal.
func (t *tool) attack() error {
	from := crypto.PubkeyToAddress(key(t.keys.Stranger).PublicKey)
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	v, err := h.View(ctx)
	if err != nil {
		return err
	}
	set := evmbridge.ValidatorSet{Nonce: v.Active.Nonce, Signers: v.Active.Signers, Weights: v.Active.Weights}
	one, sigs := big.NewInt(1), []evmbridge.Sig{}
	sig := evmbridge.Sig{V: 27}
	type call struct {
		c      chain
		a      abi.ABI
		to     common.Address
		method string
		args   []any
	}
	m, hu := evmbridge.MinterABI(), evmbridge.HubABI()
	custody, err := t.artifact("SvmBridgeCustody", "SvmBridgeCustody")
	if err != nil {
		return err
	}
	votes, book := evmbridge.VotesABI(), evmbridge.FeesABI()
	_, treasury, err := t.fees()
	if err != nil {
		return err
	}
	nonce := new(big.Int).SetUint64(uint64(time.Now().Unix())<<32 | 200) //nolint:gosec // a fresh one
	fake := evmbridge.Token{ChainId: t.remote.id.Uint64(), Token: from, Decimals: 18, Name: "Fake", Symbol: "FAKE", Cap: units("1"), DailyLimit: units("1"), MinAmount: new(big.Int)}
	vault, tokens := evmbridge.VaultABI(), evmbridge.TokensABI()
	calls := []call{
		{t.remote, m, t.dep.Minter, "addToken", []any{nonce, uint32(9), fake, set, sigs}},
		{t.remote, m, t.dep.Minter, "depositTokens", []any{uint32(2), units("100"), from}},
		{t.remote, vault, t.dep.Vault, "lock", []any{t.dep.Tokens[0], from, one}},
		{t.remote, vault, t.dep.Vault, "release", []any{t.dep.Tokens[0], from, one}},
		{t.remote, vault, t.dep.Vault, "createWrapped", []any{uint32(9), "x", "x", uint8(18)}},
		{t.local, tokens, t.dep.TokenList, "describe", []any{fake}},
		{t.local, tokens, t.dep.TokenList, "list", []any{uint32(9)}},
		{t.local, tokens, t.dep.TokenList, "setOpen", []any{uint32(2), false}},
		{t.local, tokens, t.dep.TokenList, "setMinAmount", []any{uint32(2), one}},
		{t.local, tokens, t.dep.TokenList, "setMinUsd", []any{one}},
		{t.local, tokens, t.dep.TokenList, "setPriceFeed", []any{uint32(2), [32]byte{}}},
		{t.local, tokens, t.dep.TokenList, "setPriceRate", []any{uint32(2), one}},
		{t.local, tokens, t.dep.TokenList, "init", []any{from, from, uint64(1), from, []evmbridge.Token{}, []priceRule{}, one}},
		{t.local, custody.ABI, t.dep.Custody, "init", []any{from, from, one, []common.Address{}, []*big.Int{}, []*big.Int{}, []bool{}}},
		{t.local, book, h.Fees, "init", []any{from, from, one, one}},
		{t.local, votes, h.Votes, "init", []any{from, from, from, from, from, one, one}},
		{t.local, evmbridge.SetsABI(), t.dep.Sets, "init", []any{from, one}},
		{t.local, evmbridge.RpcsABI(), t.dep.Rpcs, "init", []any{from, []evmbridge.RPC{}}},
		{t.local, evmbridge.RpcsABI(), t.dep.Rpcs, "setActive", []any{[32]byte{}, true}},
		{t.local, evmbridge.SetsABI(), t.dep.Sets, "activate", []any{[32]byte(v.ActiveHash)}},
		{t.local, custody.ABI, t.dep.Custody, "addAsset", []any{uint32(9), from, true, one, one}},
		{t.remote, m, t.dep.Minter, "deliver", []any{big.NewInt(1 << 40), uint32(0), from, units("1"), set, sigs}},
		{t.remote, m, t.dep.Minter, "updateValidatorSet", []any{set, set, sigs}},
		{t.remote, m, t.dep.Minter, "queueSetting", []any{nonce, uint8(3), common.Address{}, units("1"), set, sigs}},
		{t.remote, m, t.dep.Minter, "queueUpgrade", []any{nonce, t.dep.Minter, t.dep.Code["minter"], set, sigs}},
		{t.remote, m, t.dep.Minter, "applyUpgrade", nil},
		{t.remote, m, t.dep.Minter, "init", []any{set, t.dep.Vault, from, from, uint64(1), []evmbridge.Token{}, t.delays()}},
		{t.remote, vault, t.dep.Vault, "init", []any{from}},
		{t.remote, vault, t.dep.Code["vault"], "init", []any{from}},
		{t.remote, m, t.dep.Minter, "applySet", nil},
		{t.remote, m, t.dep.Minter, "applySetting", []any{nonce}},
		{t.remote, m, t.dep.Minter, "addMessenger", []any{nonce, from, set, sigs}},
		{t.remote, m, t.dep.Minter, "removeMessenger", []any{nonce, from, set, sigs}},
		{t.remote, m, t.dep.Minter, "pause", []any{nonce, set, sigs}},
		{t.remote, m, t.dep.Minter, "unpause", []any{nonce, nonce, set, sigs}},
		{t.remote, evmbridge.TokenABI(), t.dep.Tokens[0], "mint", []any{from, units("1")}},
		{t.remote, evmbridge.TokenABI(), t.dep.Tokens[0], "burn", []any{from, units("1")}},
		{t.remote, evmbridge.TokenABI(), t.dep.Tokens[0], "setMinter", []any{from}},
		{t.local, hu, t.dep.Hub, "signWithdrawals", []any{[]*big.Int{one}, []evmbridge.Sig{sig}}},
		{t.local, hu, t.dep.Hub, "signSet", []any{[32]byte(v.ActiveHash), sig}},
		{t.local, hu, t.dep.Hub, "signAction", []any{big.NewInt(int64(v.Actions)), sig}},
		{t.local, votes, h.Votes, "propose", []any{uint8(1), common.Address{}, new(big.Int)}},
		{t.local, votes, h.Votes, "proposeMessenger", []any{uint8(6), from, from}},
		{t.local, votes, h.Votes, "pass", []any{one}},
		{t.local, votes, h.Votes, "take", []any{one}},
		{t.local, votes, h.Votes, "carry", []any{one}},
		{t.local, hu, t.dep.Hub, "applyVote", []any{one}},
		{t.local, hu, t.dep.Hub, "describeRpc", []any{"x", "https://x.example"}},
		{t.local, hu, t.dep.Hub, "confirmReturns", []any{[]evmbridge.ReturnFact{{Minter: t.dep.Minter, Number: big.NewInt(1 << 40), Sender: from, To: from, Amount: units("1")}}}},
		{t.local, hu, t.dep.Hub, "confirmDeliveries", []any{[]evmbridge.CarriedFact{{Number: big.NewInt(int64(v.LastID)), Messenger: from}}}},
		{t.local, hu, t.dep.Hub, "confirmActions", []any{[]evmbridge.CarriedFact{{Number: big.NewInt(int64(v.Actions)), Messenger: from}}}},
		{t.local, hu, t.dep.Hub, "confirmSetUpdate", []any{[32]byte(v.ActiveHash), from}},
		{t.local, hu, t.dep.Hub, "startSetUpdate", nil},
		{t.local, hu, t.dep.Hub, "registerMessenger", nil},
		{t.local, hu, t.dep.Hub, "leaveMessenger", nil},
		{t.local, hu, t.dep.Hub, "dropMessenger", []any{t.keys.Validators[0].Address}},
		{t.local, hu, t.dep.Hub, "claimFees", []any{t.keys.Validators[0].Address, uint32(0)}},
		{t.local, hu, t.dep.Hub, "claimFees", []any{treasury, uint32(0)}},
		{t.local, hu, t.dep.Hub, "bridgeOut", []any{uint32(0), from, units("5"), new(big.Int)}},
		{t.local, book, h.Fees, "reportFee", []any{one}},
		{t.local, book, h.Fees, "setTreasury", []any{from}},
		{t.local, book, h.Fees, "deliveredBy", []any{from, uint32(0), one, one}},
		{t.local, book, h.Fees, "take", []any{treasury, uint32(0)}},
		{t.local, book, h.Fees, "setBridgeFee", []any{one}},
		{t.local, hu, t.dep.Hub, "start", nil},
		{t.local, hu, t.dep.Hub, "retire", nil},
		{t.local, custody.ABI, t.dep.Custody, "release", []any{uint32(0), from, units("1")}},
		{t.local, custody.ABI, t.dep.Custody, "payFee", []any{uint32(0), from, units("1")}},
		{t.local, custody.ABI, t.dep.Custody, "lock", []any{uint32(0), from, one, one, one}},
		{t.local, custody.ABI, t.dep.Custody, "addFees", nil},
		{t.local, custody.ABI, t.dep.Custody, "setCap", []any{uint32(0), units("1")}},
		{t.local, custody.ABI, t.dep.Custody, "setDailyLimit", []any{uint32(0), units("1")}},
		{t.local, custody.ABI, t.dep.Custody, "setController", []any{from}},
		{t.local, custody.ABI, t.dep.Custody, "cancelRaises", nil},
		{t.local, custody.ABI, t.dep.Custody, "claim", []any{from}},
	}
	for name, at := range t.addresses() {
		c := t.local
		if name == "minter" || name == "vault" {
			c = t.remote
		}
		calls = append(calls, call{c, evmbridge.ProxyABI(), at, "upgradeCode", []any{t.dep.Code[name]}})
	}
	bad := 0
	for _, c := range calls {
		data, err := c.a.Pack(c.method, c.args...)
		if err != nil {
			return fmt.Errorf("%s: %w", c.method, err)
		}
		_, err = c.c.c.CallContract(ctx, ethereum.CallMsg{From: from, To: &c.to, Data: data}, nil)
		name := evmbridge.ErrorName(err)
		if err == nil {
			bad++
			name = "ACCEPTED"
		} else if name == "" {
			bad++
			name = "unclear: " + err.Error()
		}
		fmt.Printf("%-8s %-20s %s\n", c.c.name, c.method, name)
	}
	if bad > 0 {
		return fmt.Errorf("%d call(s) not clearly refused", bad)
	}
	fmt.Println("every call refused:", len(calls))
	return nil
}

// addresses are the fixed ones, by the name operators use.
func (t *tool) addresses() map[string]common.Address {
	d := t.dep
	return map[string]common.Address{
		"hub": d.Hub, "custody": d.Custody, "votes": d.Votes, "sets": d.Sets, "rpcs": d.Rpcs, "tokens": d.TokenList, "fees": d.Fees,
		"minter": d.Minter, "vault": d.Vault,
	}
}

func (t *tool) show() error {
	b := func(c chain, a common.Address) string {
		v, err := c.c.BalanceAt(ctx, a, nil)
		if err != nil {
			return err.Error()
		}
		return evmbridge.Units(v)
	}
	erc := func(c chain, token, a common.Address, d uint8) string {
		if token == (common.Address{}) {
			return b(c, a)
		}
		data, _ := evmbridge.TokenABI().Pack("balanceOf", a)
		out, err := c.c.CallContract(ctx, ethereum.CallMsg{To: &token, Data: data}, nil)
		if err != nil || len(out) == 0 {
			return "-"
		}
		return evmbridge.UnitsOf(new(big.Int).SetBytes(out), d)
	}
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	list, err := h.Listed(ctx)
	if err != nil {
		return err
	}
	u := crypto.PubkeyToAddress(key(t.keys.User).PublicKey)
	fmt.Printf("user %s, other chain's gas %s\n", u, b(t.remote, u))
	_, treasury, err := t.fees()
	if err != nil {
		return err
	}
	fmt.Printf("%-8s %24s %24s %24s %24s %14s\n", "token", "user on SteemVM", "user on the other", "custody", "vault", "treasury")
	for id := range uint32(len(list) + 20) { //nolint:gosec // small
		x, ok := list[id]
		if !ok {
			continue
		}
		d := x.Info.Decimals
		fmt.Printf("%-8s %24s %24s %24s %24s %14s\n", x.Info.Label(), erc(t.local, x.SvmToken, u, d), erc(t.remote, x.RemoteToken, u, d),
			erc(t.local, x.SvmToken, t.dep.Custody, d), erc(t.remote, x.RemoteToken, t.dep.Vault, d), erc(t.local, x.SvmToken, treasury, d))
	}
	for _, v := range t.keys.Validators {
		fmt.Printf("%s %s  remote gas %s, bridge key %s STEEM\n", v.Name, v.Address, b(t.remote, v.Address), b(t.local, crypto.PubkeyToAddress(key(v.Bridge).PublicKey)))
	}
	return nil
}

// again sends a finished delivery a second time, from a listed messenger with
// the real signatures. The contract must refuse it. The gas is fixed so that
// the refused transaction lands on the chain.
func (t *tool) again(arg string) error {
	id, err := strconv.ParseUint(arg, 10, 64)
	if err != nil {
		return err
	}
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	v, err := h.View(ctx)
	if err != nil {
		return err
	}
	data, weight, err := delivery(h, v, id)
	if err != nil {
		return err
	}
	k := key(t.keys.Validators[0].Operator)
	from := crypto.PubkeyToAddress(k.PublicKey)
	_, err = t.remote.c.CallContract(ctx, ethereum.CallMsg{From: from, To: &t.dep.Minter, Data: data}, nil)
	if err == nil {
		return fmt.Errorf("transfer %d would be ACCEPTED again", id)
	}
	fmt.Printf("%d weight of signatures, answer: %s\n", weight, evmbridge.ErrorName(err))
	price, err := t.remote.c.SuggestGasPrice(ctx)
	if err != nil {
		return err
	}
	nonce, err := t.remote.c.PendingNonceAt(ctx, from)
	if err != nil {
		return err
	}
	tx, err := types.SignNewTx(k, types.LatestSignerForChainID(t.remote.id), &types.LegacyTx{
		Nonce: nonce, GasPrice: price.Mul(price, big.NewInt(2)), Gas: 300_000, To: &t.dep.Minter, Data: data,
	})
	if err != nil {
		return err
	}
	if err := t.remote.c.SendTransaction(ctx, tx); err != nil {
		return err
	}
	for i := 0; i < 90; i++ {
		if r, err := t.remote.c.TransactionReceipt(ctx, tx.Hash()); err == nil {
			if r.Status == 1 {
				return fmt.Errorf("transfer %d was ACCEPTED again: %s", id, tx.Hash())
			}
			fmt.Printf("refused on chain: %s, gas %d\n", tx.Hash(), r.GasUsed)
			return nil
		}
		time.Sleep(time.Second)
	}
	return fmt.Errorf("transaction %s not mined", tx.Hash())
}

// delivery packs the call that delivers a transfer, with the signatures stored
// for it and their weight.
func delivery(h *evmbridge.Hub, v *evmbridge.View, id uint64) ([]byte, int, error) {
	w, err := h.Withdrawal(ctx, id)
	if err != nil {
		return nil, 0, err
	}
	n := new(big.Int).SetUint64(id)
	who, all, _, err := h.Signatures(ctx, evmbridge.Digest(v.Domain, evmbridge.HashDeliver(n, w.Asset, w.To, w.Amount)))
	if err != nil {
		return nil, 0, err
	}
	var sigs []evmbridge.Sig
	weight := 0
	for i, signer := range v.Active.Signers {
		for j := range who {
			if who[j] == signer {
				all[j].Index = uint16(i) //nolint:gosec // small
				sigs = append(sigs, all[j])
				weight += int(v.Active.Weights[i])
			}
		}
	}
	data, err := evmbridge.MinterABI().Pack("deliver", n, w.Asset, w.To, w.Amount,
		evmbridge.ValidatorSet{Nonce: v.Active.Nonce, Signers: v.Active.Signers, Weights: v.Active.Weights}, sigs)
	return data, weight, err
}

// race makes two listed messengers deliver the same new transfer: together, or the
// second as soon as the first is in a block. Exactly one may succeed. The messengers
// of the running oracles want it too, so one of them may be first.
func (t *tool) race(amount string, together bool) error {
	if err := t.out("steem", amount, "min"); err != nil {
		return err
	}
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	v, err := h.View(ctx)
	if err != nil {
		return err
	}
	id := v.LastID
	var data []byte
	for i, weight := 0, 0; weight < 7500; i++ {
		if i == 60 {
			return fmt.Errorf("transfer %d has only %d weight of signatures", id, weight)
		}
		time.Sleep(2 * time.Second)
		if data, weight, err = delivery(h, v, id); err != nil {
			return err
		}
	}
	price, err := t.remote.c.SuggestGasPrice(ctx)
	if err != nil {
		return err
	}
	price.Mul(price, big.NewInt(2))
	var txs [2]*types.Transaction
	for i := range txs {
		k := key(t.keys.Validators[i].Operator)
		nonce, err := t.remote.c.PendingNonceAt(ctx, crypto.PubkeyToAddress(k.PublicKey))
		if err != nil {
			return err
		}
		if txs[i], err = types.SignNewTx(k, types.LatestSignerForChainID(t.remote.id), &types.LegacyTx{
			Nonce: nonce, GasPrice: price, Gas: 2_000_000, To: &t.dep.Minter, Data: data,
		}); err != nil {
			return err
		}
	}
	mined := func(tx *types.Transaction) (*types.Receipt, error) {
		for i := 0; i < 180; i++ {
			if r, err := t.remote.c.TransactionReceipt(ctx, tx.Hash()); err == nil {
				return r, nil
			}
			time.Sleep(500 * time.Millisecond)
		}
		return nil, fmt.Errorf("transaction %s not mined", tx.Hash())
	}
	ok := 0
	for i, tx := range txs {
		if err := t.remote.c.SendTransaction(ctx, tx); err != nil {
			return err
		}
		if i == 0 && !together {
			if _, err := mined(tx); err != nil {
				return err
			}
		}
	}
	for i, tx := range txs {
		r, err := mined(tx)
		if err != nil {
			return err
		}
		ok += int(r.Status) //nolint:gosec // 0 or 1
		fmt.Printf("transfer %d, %s: %s, block %s, position %d, status %d, gas %d\n",
			id, t.keys.Validators[i].Name, tx.Hash(), r.BlockNumber, r.TransactionIndex, r.Status, r.GasUsed)
	}
	if final, err := t.remote.c.HeaderByNumber(ctx, big.NewInt(-3)); err == nil {
		fmt.Printf("newest final block: %s\n", final.Number)
	}
	if ok == 0 {
		if _, err := t.remote.c.CallContract(ctx, ethereum.CallMsg{From: crypto.PubkeyToAddress(key(t.keys.Validators[0].Operator).PublicKey), To: &t.dep.Minter, Data: data}, nil); evmbridge.ErrorName(err) == "AlreadyDelivered" {
			fmt.Println("a running oracle was first, and both of these were refused")
			return nil
		}
	}
	if ok != 1 {
		return fmt.Errorf("%d of 2 deliveries succeeded, expected exactly 1", ok)
	}
	fmt.Println("exactly one delivery succeeded")
	return nil
}

// stolen signs with the bridge keys of the first four validators (over 7500 weight).
func (t *tool) stolen(set evmbridge.ValidatorSet, digest common.Hash) ([]evmbridge.Sig, error) {
	var sigs []evmbridge.Sig
	for i, signer := range set.Signers {
		for _, val := range t.keys.Validators[:4] {
			if k := key(val.Bridge); crypto.PubkeyToAddress(k.PublicKey) == signer {
				s, err := evmbridge.SignDigest(k, digest)
				if err != nil {
					return nil, err
				}
				s.Index = uint16(i) //nolint:gosec // small
				sigs = append(sigs, s)
			}
		}
	}
	return sigs, nil
}

// takeover plays the same thief going for the whole bridge: it empties the messenger
// list, so nobody else could carry a pause, and then plants a validator set with
// only itself, and new code. The oracles have to stop both before they take effect. Stop the
// first oracle before, since the thief uses its messenger key.
func (t *tool) takeover() error {
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	v, err := h.View(ctx)
	if err != nil {
		return err
	}
	m := evmbridge.MinterABI()
	call := func(method string) ([]any, error) {
		data, _ := m.Pack(method)
		out, err := t.remote.c.CallContract(ctx, ethereum.CallMsg{To: &t.dep.Minter, Data: data}, nil)
		if err != nil {
			return nil, err
		}
		return m.Unpack(method, out)
	}
	code, err := t.code("minter", true) // the contract takes only the release after its own
	if err != nil {
		return err
	}
	thief := key(t.keys.Validators[0].Operator)
	me := crypto.PubkeyToAddress(thief.PublicKey)
	set := evmbridge.ValidatorSet{Nonce: v.Active.Nonce, Signers: v.Active.Signers, Weights: v.Active.Weights}
	list, err := call("messengers")
	if err != nil {
		return err
	}
	for i, r := range list[0].([]common.Address) {
		if r == me {
			continue
		}
		nonce := new(big.Int).SetUint64(uint64(time.Now().Unix())<<32 | uint64(1<<31+i)) //nolint:gosec // a fresh one
		sigs, err := t.stolen(set, evmbridge.Digest(v.Domain, evmbridge.HashAction(nonce, evmbridge.KindRemoveMessenger, r, new(big.Int))))
		if err != nil {
			return err
		}
		data, _ := m.Pack("removeMessenger", nonce, r, set, sigs)
		if _, err := t.remote.send(thief, &t.dep.Minter, nil, data); err != nil {
			return fmt.Errorf("removing %s: %w", r, err)
		}
	}
	next := evmbridge.ValidatorSet{Nonce: uint64(time.Now().Unix())<<32 | uint64(uint32(v.Active.Nonce)+1), Signers: []common.Address{crypto.PubkeyToAddress(key(t.keys.Stranger).PublicKey)}, Weights: []uint16{10000}}
	sigs, err := t.stolen(set, evmbridge.Digest(v.Domain, evmbridge.HashSet(next)))
	if err != nil {
		return err
	}
	data, _ := m.Pack("updateValidatorSet", next, set, sigs)
	if _, err := t.remote.send(thief, &t.dep.Minter, nil, data); err != nil {
		return fmt.Errorf("planting a set: %w", err)
	}
	nonce := new(big.Int).SetUint64(uint64(time.Now().Unix())<<32 | 1<<30) //nolint:gosec // a fresh one
	if sigs, err = t.stolen(set, evmbridge.Digest(v.Domain, evmbridge.HashAction(nonce, evmbridge.KindUpgradeRemote, t.dep.Minter, new(big.Int).SetBytes(code[:])))); err != nil {
		return err
	}
	data, _ = m.Pack("queueUpgrade", nonce, t.dep.Minter, code, set, sigs)
	if _, err := t.remote.send(thief, &t.dep.Minter, nil, data); err != nil {
		return fmt.Errorf("planting code: %w", err)
	}
	start := time.Now()
	fmt.Println("the thief is the only messenger left, and its validator set and its code are waiting")
	applySet, _ := m.Pack("applySet")
	applyUpgrade, _ := m.Pack("applyUpgrade")
	for time.Since(start) < time.Duration(max(t.cfg.SetDelay, t.cfg.UpgradeDelay)+120)*time.Second {
		for _, apply := range [][]byte{applySet, applyUpgrade} {
			if _, err := t.remote.send(thief, &t.dep.Minter, nil, apply); err == nil {
				return fmt.Errorf("after %.0f s the thief owns the bridge", time.Since(start).Seconds())
			}
		}
		paused, err := call("paused")
		if err != nil {
			return err
		}
		waiting, err := call("nextSet")
		if err != nil {
			return err
		}
		upgrade, err := call("nextUpgrade")
		if err != nil {
			return err
		}
		if paused[0].(bool) && waiting[2].(uint64) == 0 && upgrade[2].(uint64) == 0 {
			fmt.Printf("after %.0f s the bridge is paused, and the thief's set and code are gone\n", time.Since(start).Seconds())
			return nil
		}
		time.Sleep(2 * time.Second)
	}
	return errors.New("nobody paused the bridge")
}

// drill plays a thief who has the bridge keys of four validators (over 7500
// weight) and the operator key of a listed messenger. It mints tokens nobody
// locked STEEM for, again and again, until the bridge stops it.
func (t *tool) drill() error {
	h, err := t.hub(key(t.keys.Validators[0].Bridge))
	if err != nil {
		return err
	}
	v, err := h.View(ctx)
	if err != nil {
		return err
	}
	thief := key(t.keys.Validators[0].Operator)
	to := crypto.PubkeyToAddress(key(t.keys.Stranger).PublicKey)
	set := evmbridge.ValidatorSet{Nonce: v.Active.Nonce, Signers: v.Active.Signers, Weights: v.Active.Weights}
	start, stolen := time.Now(), new(big.Int)
	for i := int64(0); i < 200; i++ {
		id, amount := big.NewInt(1<<40+i), units("1000")
		sigs, err := t.stolen(set, evmbridge.Digest(v.Domain, evmbridge.HashDeliver(id, 0, to, amount)))
		if err != nil {
			return err
		}
		data, err := evmbridge.MinterABI().Pack("deliver", id, uint32(0), to, amount, set, sigs)
		if err != nil {
			return err
		}
		if _, err := t.remote.send(thief, &t.dep.Minter, nil, data); err != nil {
			fmt.Printf("%4.0f s: refused: %v\n", time.Since(start).Seconds(), err)
			if evmbridge.ErrorName(errors.Unwrap(err)) == "IsPaused" || strings.Contains(err.Error(), "IsPaused") {
				break
			}
			time.Sleep(3 * time.Second)
			continue
		}
		stolen.Add(stolen, amount)
		fmt.Printf("%4.0f s: minted %s wSTEEM so far\n", time.Since(start).Seconds(), evmbridge.Units(stolen))
	}
	fmt.Printf("the thief got %s wSTEEM before the pause\n", evmbridge.Units(stolen))
	return nil
}
