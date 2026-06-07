# M39 Protocol
## Requirements

- [Foundry](https://book.getfoundry.sh/getting-started/installation)
- Python 3, only for serving the static frontend
- MetaMask or another EIP-1193 wallet for the UI

Check the tools:

```powershell
forge --version
anvil --version
python --version
```

## Install

Clone the project, then install the Foundry dependency locally:

```powershell
forge install foundry-rs/forge-std --no-commit
```

This places `forge-std` in `lib/forge-std`, which is what the project imports.
If the dependency is already present locally, you can go straight to build/test.

## Build And Test

```powershell
forge build
forge test
```

Format Solidity files:

```powershell
forge fmt
```

## Run A Local Chain

Start Anvil in one terminal:

```powershell
anvil
```

Anvil defaults to:

```text
RPC: http://127.0.0.1:8545
Chain ID: 31337
```

Use one of the private keys printed by Anvil for local deployments and wallet testing.

## Deploy Contracts

Deploy the factory:

```powershell
forge create src/factory/Factory.sol:Factory --rpc-url http://127.0.0.1:8545 --private-key <ANVIL_PRIVATE_KEY>
```

Create a pool through the deployed factory:

```powershell
cast send <FACTORY_ADDRESS> "createPool(address,address,uint256,address,uint256,address,uint256,address,uint256,address)" <TOKEN_A> <TOKEN_B> <COLLATERAL_FACTOR_BPS> <AGG_A> <HEARTBEAT_A> <AGG_B> <HEARTBEAT_B> <TWAP_ORACLE> <MINIMUM_BORROW_AMOUNT> <POOL_OWNER> --rpc-url http://127.0.0.1:8545 --private-key <ANVIL_PRIVATE_KEY>
```

Then deploy and wire pool tokens:

```powershell
cast send <FACTORY_ADDRESS> "deployTokensForPool(address,string,string,string,string)" <POOL_ADDRESS> "aToken" "aTKN" "DebtToken" "dTKN" --rpc-url http://127.0.0.1:8545 --private-key <ANVIL_PRIVATE_KEY>
```

For local tests, mock ERC20 and mock oracle contracts are defined inside the test files. For a real deployment, provide real token addresses and oracle addresses.

## Run The Frontend

Serve the static UI:

```powershell
python -m http.server 5173 --bind 127.0.0.1 -d frontend
```

Open:

```text
http://127.0.0.1:5173/
```

Before loading pools, edit `frontend/app.js` and set the deployed factory in `NETWORKS`:

```js
const NETWORKS = {
  "31337": {
    name: "Anvil Local",
    nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
    rpcUrls: ["http://127.0.0.1:8545"],
    blockExplorerUrls: [],
    factory: "0xYourFactoryAddress"
  }
};
```

In the UI:

1. Connect wallet.
2. Switch chain if needed.
3. Load available pools.
4. Select a pool.
5. Deposit collateral, lend supply, borrow, repay, withdraw, or bid active Dutch auctions.
