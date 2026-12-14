# Foundry

**Foundry is a portable, modular toolkit for Ethereum application development
written in Rust.**

Foundry consists of:

- **Forge**: Ethereum testing framework (like Truffle, Hardhat and DappTools).
- **Cast**: Tool for interacting with EVM contracts, sending transactions, and
  getting chain data.
- **Anvil**: Local Ethereum node, akin to Ganache or Hardhat Network.
- **Chisel**: Solidity REPL.

## Documentation

[Foundry book](https://book.getfoundry.sh/)

## Usage

### Build

```shell
forge build
```

### Test

```shell
forge test
```

### Format

```shell
forge fmt
```

### Gas Snapshots

```shell
forge snapshot
```

### Anvil

```shell
anvil
```

### Deploy

```bash
set -a
. ./.env
set +a
: "${ORACLE_SIGNER_ADDRESS:?set ORACLE_SIGNER_ADDRESS}"
forge script script/FabricaMarketplaceZone.s.sol \
  --rpc-url sepolia \
  --account "$DEPLOYER_ACCOUNT" \
  --broadcast \
  --verifier etherscan \
  --verify \
  --sig "run(address)" \
  "$ORACLE_SIGNER_ADDRESS"
```

### Help

Read the [Foundry book](https://book.getfoundry.sh/) for command help. Do not run
Foundry `--help` commands inside this repository. See `AGENTS.md` for the safe
help procedure.

### Deploying

See **[`DEPLOYMENT.md`](./DEPLOYMENT.md)** for the full deploy flow —
environment setup, script conventions, pre-deploy checklist, Safe
multisig pattern for mainnet, and post-deploy address-recording
discipline.

For UUPS-proxy upgrades to existing deployments (FabricaToken,
FabricaValidator), see **[`UPGRADE-RUNBOOK.md`](./UPGRADE-RUNBOOK.md)**.
The Fabrica lending pool stack lives in the
[`fabrica-land/metastreet-contracts-v2`](https://github.com/fabrica-land/metastreet-contracts-v2)
fork, with its own deploy scripts and upgrade runbook.

For the guarded lending price oracle used by future pool launches, see
**[`GUARDED-PRICE-ORACLE-RUNBOOK.md`](./GUARDED-PRICE-ORACLE-RUNBOOK.md)**.

Quick reference (sepolia / dev only — mainnet uses Safe multisig per
DEPLOYMENT.md):

```bash
set -a
. ./.env
set +a
: "${ORACLE_SIGNER_ADDRESS:?set ORACLE_SIGNER_ADDRESS}"

forge script \
    --rpc-url sepolia \
    script/FabricaMarketplaceZone.s.sol \
    --account "$DEPLOYER_ACCOUNT" \
    --broadcast \
    --verifier etherscan \
    --verify \
    --sig "run(address)" \
    "$ORACLE_SIGNER_ADDRESS"
```

## Live Mainnet Marketplace Zone

The live Ethereum mainnet fulfiller-binding marketplace zone (`ENG-5427`) is
committed as [`src/FabricaMarketplaceZoneV2.sol`](./src/FabricaMarketplaceZoneV2.sol)
(contract name `FabricaMarketplaceZone`, kept alongside the legacy
`src/FabricaMarketplaceZone.sol` without overwriting it).
[`script/Eng5427DeployZone.s.sol`](./script/Eng5427DeployZone.s.sol) records that
EOA-signed deploy; new mainnet deploys follow the Safe multisig flow in
[`DEPLOYMENT.md`](./DEPLOYMENT.md).

- **Network**: Ethereum Mainnet (`chainId: 1`)
- **Contract address**: `0xbc543d00F9097e5F2413e00dFAd28E82b7Ba7d80`
- **Deploy transaction**: `0xbfdb552a5e34e6560bb5f7f611bd207a2998d1068bd80c5b11e4d95a0b4efacc` (block `26313566`)
- **Constructor argument (`oracleSigner`)**: `0x3fE51ba59dDA319d5Ac3Bf372993Ec0705dC62CB`
- **On-chain deploy record**: [`broadcast/ENG-5427/1/run-onchain.json`](./broadcast/ENG-5427/1/run-onchain.json)
- **Compiler & settings**: `solc 0.8.35+commit.47b9dedd` (matching the live CBOR
  compiler tag; `0.8.37+commit.f401782d` emits identical CBOR-stripped
  bytecode), optimizer enabled (`runs = 1`), `via_ir = false`,
  `evm_version = "prague"`, `bytecode_hash = "ipfs"` (matches `[profile.default]`
  in `foundry.toml`).

### Reproducing the bytecode match

```bash
forge build --use 0.8.35
python3 - <<'PY'
import json, subprocess

art = json.load(open("out/FabricaMarketplaceZoneV2.sol/FabricaMarketplaceZone.json"))
cr = bytes.fromhex(art["bytecode"]["object"][2:])
cbor_len = int.from_bytes(cr[-2:], "big")
stripped = cr[: -(cbor_len + 2)]
k = subprocess.check_output(["cast", "keccak", "0x" + stripped.hex()], text=True).strip()
assert k == "0x0d27549db16c9bb3564949b94c5daf5585301cfb2c7e9121affebbad8a975596", k
print("creation CBOR-stripped keccak256 MATCH:", k)
PY
```

The CBOR-stripped creation bytecode (`0x0d27549db16c9bb3564949b94c5daf5585301cfb2c7e9121affebbad8a975596`,
4,611 bytes) and CBOR-stripped runtime bytecode with immutables substituted
(`0xd561656de2abfb7b9edc2c7a3da4d74f121b6ea8af3848a231f14fdec2a715e8`, 4,278
bytes) match the live mainnet contract byte-for-byte. Only the trailing 51-byte
CBOR metadata hash differs by checkout path because Foundry auto-remappings
embed the absolute build directory path in compiler metadata.

## License

[MIT](LICENSE)
