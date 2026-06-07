# Lending Pools UI

Static UI for the Foundry lending protocol.

## Run

```powershell
python -m http.server 5173 --bind 127.0.0.1 -d frontend
```

Open:

```text
http://127.0.0.1:5173/
```

## Use

1. Connect a wallet with an injected EIP-1193 provider, such as MetaMask.
2. Set each network and deployed `Factory` address in `NETWORKS` inside `frontend/app.js`.
3. Use the network selector and switch button when you need to change chain.
4. Load available pools and select a pool from the sidebar.
5. Use the action forms for collateral deposit, supply lending, borrowing, repayment, and withdrawals.
6. Pool details show supply cap, borrowed amount, and borrow remaining liquidity.
7. Active liquidation auctions are shown from `auctions`; bidding approves the borrow token first when needed.
