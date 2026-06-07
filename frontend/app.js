const ZERO_ADDRESS = "0x0000000000000000000000000000000000000000";

// Manually set network metadata and factory addresses here. Keys are decimal chain IDs.
// rpcUrls are only needed when the wallet has not added that chain yet.
const NETWORKS = {
  "31337": {
    name: "Anvil Local",
    nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
    rpcUrls: ["http://127.0.0.1:8545"],
    blockExplorerUrls: [],
    factory: "",
  },
  "1": {
    name: "Ethereum",
    nativeCurrency: { name: "Ether", symbol: "ETH", decimals: 18 },
    rpcUrls: [],
    blockExplorerUrls: ["https://etherscan.io"],
    factory: "",
  },
  "11155111": {
    name: "Sepolia",
    nativeCurrency: { name: "Sepolia Ether", symbol: "ETH", decimals: 18 },
    rpcUrls: [],
    blockExplorerUrls: ["https://sepolia.etherscan.io"],
    factory: "",
  },
};

const selectors = {
  factory: {
    allPoolsLength: "0xefde4e64",
    allPools: "0x41d1de97",
  },
  pool: {
    aToken: "0xa0c1f15e",
    auctions: "0x571a26a0",
    auctionsLength: "0xd3cc6eb2",
    auctionCurrentPrice: "0x2204b3ca",
    bid: "0x598647f8",
    borrow: "0xc5ebeaec",
    borrowBalanceOf: "0x374c49b4",
    borrowFeeBps: "0xb76b0aa7",
    borrowToken: "0x456dc17a",
    closeFactorBps: "0x4654440b",
    collateralBalance: "0xa1bf2840",
    collateralFactorBps: "0x7f5007ed",
    collateralToken: "0xb2016bd4",
    debtToken: "0xf8d89898",
    depositCollateral: "0xbad4a01f",
    depositSupply: "0xea51be9d",
    liquidationProtocolFeeBps: "0xc20d0b41",
    maxSupplyAmount: "0xb0dc4efc",
    minimumBorrowAmount: "0x08c7e366",
    repay: "0x371fd8e6",
    withdrawCollateral: "0x6112fe2e",
    withdrawSupply: "0x9504ad6d",
  },
  erc20: {
    approve: "0x095ea7b3",
    allowance: "0xdd62ed3e",
    balanceOf: "0x70a08231",
    decimals: "0x313ce567",
    symbol: "0x95d89b41",
    totalSupply: "0x18160ddd",
  },
};

const state = {
  account: "",
  chainId: "",
  factory: "",
  pools: [],
  selectedPool: null,
  selectedIndex: -1,
  busy: false,
};

const els = {
  accountLabel: document.querySelector("#accountLabel"),
  auctionList: document.querySelector("#auctionList"),
  borrowedAmount: document.querySelector("#borrowedAmount"),
  borrowFee: document.querySelector("#borrowFee"),
  borrowRemaining: document.querySelector("#borrowRemaining"),
  borrowWalletBalance: document.querySelector("#borrowWalletBalance"),
  chainSelect: document.querySelector("#chainSelect"),
  closeFactor: document.querySelector("#closeFactor"),
  collateralFactor: document.querySelector("#collateralFactor"),
  collateralWalletBalance: document.querySelector("#collateralWalletBalance"),
  connectBtn: document.querySelector("#connectBtn"),
  emptyState: document.querySelector("#emptyState"),
  factoryAddressLabel: document.querySelector("#factoryAddressLabel"),
  loadPoolsBtn: document.querySelector("#loadPoolsBtn"),
  liquidationProtocolFee: document.querySelector("#liquidationProtocolFee"),
  maxSupply: document.querySelector("#maxSupply"),
  minimumBorrow: document.querySelector("#minimumBorrow"),
  networkLabel: document.querySelector("#networkLabel"),
  poolCount: document.querySelector("#poolCount"),
  poolList: document.querySelector("#poolList"),
  poolSubtitle: document.querySelector("#poolSubtitle"),
  poolTitle: document.querySelector("#poolTitle"),
  poolWorkspace: document.querySelector("#poolWorkspace"),
  refreshAuctionsBtn: document.querySelector("#refreshAuctionsBtn"),
  refreshBtn: document.querySelector("#refreshBtn"),
  switchChainBtn: document.querySelector("#switchChainBtn"),
  toast: document.querySelector("#toast"),
  userCollateral: document.querySelector("#userCollateral"),
  userDebt: document.querySelector("#userDebt"),
};

function requireProvider() {
  if (!window.ethereum) {
    throw new Error("No injected wallet found. Please open this UI with MetaMask or another EIP-1193 wallet.");
  }
  return window.ethereum;
}

function strip0x(value) {
  return String(value || "").replace(/^0x/i, "");
}

function isAddress(value) {
  return /^0x[a-fA-F0-9]{40}$/.test(String(value || ""));
}

function padHex(hex) {
  return strip0x(hex).padStart(64, "0");
}

function encodeUint(value) {
  return BigInt(value).toString(16).padStart(64, "0");
}

function encodeAddress(address) {
  if (!isAddress(address)) throw new Error(`Invalid address: ${address}`);
  return padHex(address);
}

function encodeCall(selector, args = []) {
  return selector + args.join("");
}

function wordAt(hex, index) {
  const clean = strip0x(hex);
  return clean.slice(index * 64, (index + 1) * 64).padStart(64, "0");
}

function decodeUint(hex, index = 0) {
  return BigInt("0x" + wordAt(hex, index));
}

function decodeAddress(hex, index = 0) {
  return "0x" + wordAt(hex, index).slice(24);
}

function decodeBool(hex, index = 0) {
  return decodeUint(hex, index) !== 0n;
}

function decodeString(hex) {
  const clean = strip0x(hex);
  if (!clean || clean.length < 128) return "";
  const offset = Number(BigInt("0x" + clean.slice(0, 64)));
  const lengthStart = offset * 2;
  const length = Number(BigInt("0x" + clean.slice(lengthStart, lengthStart + 64)));
  const dataStart = lengthStart + 64;
  const bytes = clean.slice(dataStart, dataStart + length * 2);
  const chars = bytes.match(/.{1,2}/g) || [];
  return new TextDecoder().decode(new Uint8Array(chars.map((byte) => parseInt(byte, 16))));
}

function formatAddress(address) {
  if (!isAddress(address)) return "-";
  return `${address.slice(0, 6)}...${address.slice(-4)}`;
}

function bps(value) {
  return `${(Number(value) / 100).toFixed(2)}%`;
}

function parseUnits(input, decimals) {
  const raw = String(input || "").trim();
  if (!/^\d+(\.\d+)?$/.test(raw)) throw new Error("Amount must be a positive number.");
  const [whole, fraction = ""] = raw.split(".");
  if (fraction.length > decimals) throw new Error(`Token only supports ${decimals} decimals.`);
  return BigInt(whole) * 10n ** BigInt(decimals) + BigInt((fraction + "0".repeat(decimals)).slice(0, decimals));
}

function formatUnits(value, decimals, maxFraction = 4) {
  const amount = BigInt(value || 0);
  const scale = 10n ** BigInt(decimals);
  const whole = amount / scale;
  const fraction = amount % scale;
  if (fraction === 0n || maxFraction === 0) return whole.toString();
  const padded = fraction.toString().padStart(decimals, "0").slice(0, maxFraction);
  const trimmed = padded.replace(/0+$/, "");
  return trimmed ? `${whole}.${trimmed}` : whole.toString();
}

function showToast(message, isError = false) {
  els.toast.textContent = message;
  els.toast.classList.toggle("error", isError);
  els.toast.classList.remove("hidden");
  window.clearTimeout(showToast.timer);
  showToast.timer = window.setTimeout(() => els.toast.classList.add("hidden"), 5200);
}

async function rpc(method, params) {
  return requireProvider().request({ method, params });
}

async function call(to, data) {
  if (!isAddress(to)) throw new Error("Contract address is invalid.");
  return rpc("eth_call", [{ to, data }, "latest"]);
}

async function send(to, data) {
  if (!state.account) await connect();
  const hash = await rpc("eth_sendTransaction", [{ from: state.account, to, data }]);
  showToast(`Transaction sent: ${hash}`);
  await waitForReceipt(hash);
  showToast("Transaction confirmed.");
  return hash;
}

async function waitForReceipt(hash) {
  for (;;) {
    const receipt = await rpc("eth_getTransactionReceipt", [hash]);
    if (receipt) {
      if (receipt.status && receipt.status !== "0x1") throw new Error("Transaction reverted.");
      return receipt;
    }
    await new Promise((resolve) => setTimeout(resolve, 1200));
  }
}

async function readUint(to, selector, args = []) {
  return decodeUint(await call(to, encodeCall(selector, args)));
}

async function readAddress(to, selector, args = []) {
  return decodeAddress(await call(to, encodeCall(selector, args)));
}

async function tokenDecimals(token) {
  if (!isAddress(token) || token === ZERO_ADDRESS) return 18;
  try {
    return Number(await readUint(token, selectors.erc20.decimals));
  } catch {
    return 18;
  }
}

async function tokenSymbol(token) {
  if (!isAddress(token) || token === ZERO_ADDRESS) return "TOKEN";
  try {
    const result = await call(token, selectors.erc20.symbol);
    const decoded = decodeString(result);
    if (decoded) return decoded;
  } catch {}
  return formatAddress(token);
}

async function tokenBalance(token, account) {
  if (!isAddress(account) || !isAddress(token)) return 0n;
  return readUint(token, selectors.erc20.balanceOf, [encodeAddress(account)]);
}

async function tokenTotalSupply(token) {
  if (!isAddress(token) || token === ZERO_ADDRESS) return 0n;
  return readUint(token, selectors.erc20.totalSupply);
}

async function ensureAllowance(token, spender, amount) {
  const allowance = await readUint(token, selectors.erc20.allowance, [encodeAddress(state.account), encodeAddress(spender)]);
  if (allowance >= amount) return;
  showToast("Approval required. Confirm the approval transaction in your wallet.");
  await send(token, encodeCall(selectors.erc20.approve, [encodeAddress(spender), encodeUint(amount)]));
}

async function connect() {
  const accounts = await rpc("eth_requestAccounts", []);
  state.account = accounts[0] || "";
  state.chainId = await rpc("eth_chainId", []);
  renderWallet();
  renderFactory();
  await loadPools();
  if (state.selectedPool) await loadPoolDetails(state.selectedIndex);
}

function chainIdDecimal() {
  return state.chainId ? BigInt(state.chainId).toString(10) : "";
}

function configuredFactory() {
  const factory = NETWORKS[chainIdDecimal()]?.factory || "";
  return isAddress(factory) ? factory : "";
}

function chainIdHex(decimalChainId) {
  return `0x${BigInt(decimalChainId).toString(16)}`;
}

function renderWallet() {
  els.accountLabel.textContent = state.account ? formatAddress(state.account) : "Connect wallet";
  const currentChain = chainIdDecimal();
  const chainName = NETWORKS[currentChain]?.name || (currentChain ? `Chain ${currentChain}` : "No wallet connected");
  els.networkLabel.textContent = chainName;
  els.connectBtn.textContent = state.account ? "Connected" : "Connect";
  if (currentChain && NETWORKS[currentChain]) {
    els.chainSelect.value = currentChain;
  }
}

function renderFactory() {
  const factory = configuredFactory();
  state.factory = factory;
  if (!state.chainId) {
    els.factoryAddressLabel.textContent = "Connect wallet to resolve factory";
  } else if (!factory) {
    els.factoryAddressLabel.textContent = `No factory configured for chain ${chainIdDecimal()}`;
  } else {
    els.factoryAddressLabel.textContent = factory;
  }
}

function renderChainOptions() {
  els.chainSelect.innerHTML = "";
  Object.entries(NETWORKS).forEach(([chainId, network]) => {
    const option = document.createElement("option");
    option.value = chainId;
    option.textContent = network.name || `Chain ${chainId}`;
    els.chainSelect.appendChild(option);
  });

  const preferred = chainIdDecimal() || Object.keys(NETWORKS)[0] || "";
  if (preferred) els.chainSelect.value = preferred;
}

async function switchChain() {
  const chainId = els.chainSelect.value;
  const network = NETWORKS[chainId];
  if (!network) throw new Error("Selected network is not configured.");

  const hexChainId = chainIdHex(chainId);
  try {
    await rpc("wallet_switchEthereumChain", [{ chainId: hexChainId }]);
  } catch (error) {
    if (error?.code !== 4902) throw error;
    if (!network.rpcUrls?.length) {
      throw new Error(`Wallet does not know ${network.name}. Add rpcUrls for chain ${chainId} in NETWORKS.`);
    }
    await rpc("wallet_addEthereumChain", [{
      chainId: hexChainId,
      chainName: network.name,
      nativeCurrency: network.nativeCurrency,
      rpcUrls: network.rpcUrls,
      blockExplorerUrls: network.blockExplorerUrls || [],
    }]);
  }

  state.chainId = await rpc("eth_chainId", []);
  state.pools = [];
  state.selectedPool = null;
  state.selectedIndex = -1;
  renderWallet();
  renderFactory();
  renderPools();
  renderWorkspace();
  if (configuredFactory()) await loadPools();
}

async function loadPools() {
  if (!state.chainId) {
    state.chainId = await rpc("eth_chainId", []);
  }
  renderFactory();
  if (!state.factory) {
    throw new Error(`No factory configured for chain ${chainIdDecimal()}. Set NETWORKS in frontend/app.js.`);
  }

  const length = Number(await readUint(state.factory, selectors.factory.allPoolsLength));
  const pools = [];
  for (let i = 0; i < length; i += 1) {
    const address = await readAddress(state.factory, selectors.factory.allPools, [encodeUint(i)]);
    const summary = await readPoolSummary(address);
    const metrics = await readPoolMetrics({ address, ...summary });
    pools.push({ address, ...summary, ...metrics });
  }
  state.pools = pools;
  state.selectedPool = null;
  state.selectedIndex = -1;
  renderPools();
  renderWorkspace();
}

async function readPoolSummary(address) {
  const [
    borrowToken,
    collateralToken,
    debtToken,
    collateralFactor,
    borrowFee,
    closeFactor,
    minimumBorrowAmount,
    maxSupplyAmount,
    liquidationProtocolFeeBps,
  ] = await Promise.all([
    readAddress(address, selectors.pool.borrowToken),
    readAddress(address, selectors.pool.collateralToken),
    readAddress(address, selectors.pool.debtToken),
    readUint(address, selectors.pool.collateralFactorBps),
    readUint(address, selectors.pool.borrowFeeBps),
    readUint(address, selectors.pool.closeFactorBps),
    readUint(address, selectors.pool.minimumBorrowAmount),
    readUint(address, selectors.pool.maxSupplyAmount),
    readUint(address, selectors.pool.liquidationProtocolFeeBps),
  ]);
  const [borrowSymbol, collateralSymbol, borrowDecimals, collateralDecimals] = await Promise.all([
    tokenSymbol(borrowToken),
    tokenSymbol(collateralToken),
    tokenDecimals(borrowToken),
    tokenDecimals(collateralToken),
  ]);
  return {
    borrowToken,
    collateralToken,
    debtToken,
    collateralFactor,
    borrowFee,
    closeFactor,
    minimumBorrowAmount,
    maxSupplyAmount,
    liquidationProtocolFeeBps,
    borrowSymbol,
    collateralSymbol,
    borrowDecimals,
    collateralDecimals,
  };
}

async function readPoolMetrics(pool) {
  const [borrowedAmount, borrowRemaining] = await Promise.all([
    tokenTotalSupply(pool.debtToken),
    tokenBalance(pool.borrowToken, pool.address),
  ]);
  return { borrowedAmount, borrowRemaining };
}

function renderPools() {
  els.poolCount.textContent = state.pools.length;
  if (state.pools.length === 0) {
    els.poolList.className = "pool-items empty";
    els.poolList.textContent = "No pools found in this factory.";
    return;
  }

  els.poolList.className = "pool-items";
  els.poolList.innerHTML = "";
  state.pools.forEach((pool, index) => {
    const button = document.createElement("button");
    button.className = `pool-item${index === state.selectedIndex ? " active" : ""}`;
    button.innerHTML = `
      <strong>${pool.collateralSymbol} / ${pool.borrowSymbol}</strong>
      <span>${pool.address}</span>
      <div class="pool-item-meta">
        <b>${formatUnits(pool.borrowedAmount || 0n, pool.borrowDecimals)} ${pool.borrowSymbol} borrowed</b>
        <i>${formatUnits(pool.borrowRemaining || 0n, pool.borrowDecimals)} left in pool</i>
      </div>
    `;
    button.addEventListener("click", () => loadPoolDetails(index).catch(handleError));
    els.poolList.appendChild(button);
  });
}

function renderWorkspace() {
  const hasPool = Boolean(state.selectedPool);
  els.emptyState.classList.toggle("hidden", hasPool);
  els.poolWorkspace.classList.toggle("hidden", !hasPool);
}

async function loadPoolDetails(index) {
  state.selectedIndex = index;
  const base = state.pools[index];
  const summary = { ...base, ...(await readPoolSummary(base.address)) };
  const updated = { ...summary, ...(await readPoolMetrics(summary)) };
  state.pools[index] = updated;
  state.selectedPool = updated;

  renderPools();
  renderWorkspace();
  renderPoolSummary(updated);
  await Promise.all([loadBalances(), loadAuctions()]);
}

function renderPoolSummary(pool) {
  els.poolTitle.textContent = `${pool.collateralSymbol} collateral / ${pool.borrowSymbol} borrow`;
  els.poolSubtitle.textContent = pool.address;
  els.collateralFactor.textContent = bps(pool.collateralFactor);
  els.borrowFee.textContent = bps(pool.borrowFee);
  els.closeFactor.textContent = bps(pool.closeFactor);
  els.minimumBorrow.textContent = `${formatUnits(pool.minimumBorrowAmount, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.maxSupply.textContent = pool.maxSupplyAmount === 0n ? "Unlimited" : `${formatUnits(pool.maxSupplyAmount, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.borrowedAmount.textContent = `${formatUnits(pool.borrowedAmount || 0n, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.borrowRemaining.textContent = `${formatUnits(pool.borrowRemaining || 0n, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.liquidationProtocolFee.textContent = bps(pool.liquidationProtocolFeeBps);
}

async function loadBalances() {
  const pool = state.selectedPool;
  if (!pool || !state.account) {
    els.userCollateral.textContent = "-";
    els.userDebt.textContent = "-";
    els.borrowWalletBalance.textContent = "-";
    els.collateralWalletBalance.textContent = "-";
    return;
  }
  const [collateral, debt, borrowWallet, collateralWallet] = await Promise.all([
    readUint(pool.address, selectors.pool.collateralBalance, [encodeAddress(state.account)]),
    readUint(pool.address, selectors.pool.borrowBalanceOf, [encodeAddress(state.account)]),
    tokenBalance(pool.borrowToken, state.account),
    tokenBalance(pool.collateralToken, state.account),
  ]);
  els.userCollateral.textContent = `${formatUnits(collateral, pool.collateralDecimals)} ${pool.collateralSymbol}`;
  els.userDebt.textContent = `${formatUnits(debt, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.borrowWalletBalance.textContent = `${formatUnits(borrowWallet, pool.borrowDecimals)} ${pool.borrowSymbol}`;
  els.collateralWalletBalance.textContent = `${formatUnits(collateralWallet, pool.collateralDecimals)} ${pool.collateralSymbol}`;
}

async function refreshSelectedPoolMetrics() {
  if (!state.selectedPool) return;
  const metrics = await readPoolMetrics(state.selectedPool);
  state.selectedPool = { ...state.selectedPool, ...metrics };
  state.pools[state.selectedIndex] = state.selectedPool;
  renderPoolSummary(state.selectedPool);
}

async function loadAuctions() {
  const pool = state.selectedPool;
  if (!pool) return;
  const length = Number(await readUint(pool.address, selectors.pool.auctionsLength));
  const auctions = [];
  for (let id = 0; id < length; id += 1) {
    const auction = await readAuction(pool, id);
    const active = auction.active;
    if (!active) continue;
    auctions.push(auction);
  }
  renderAuctions(auctions);
}

async function readAuction(pool, id) {
  const data = await call(pool.address, encodeCall(selectors.pool.auctions, [encodeUint(id)]));
  let currentPrice = 0n;
  try {
    currentPrice = await readUint(pool.address, selectors.pool.auctionCurrentPrice, [encodeUint(id)]);
  } catch {}

  return {
    id,
    borrower: decodeAddress(data, 0),
    lot: decodeUint(data, 1),
    tab: decodeUint(data, 2),
    liqDebt: decodeUint(data, 3),
    startPrice: decodeUint(data, 4),
    startTime: decodeUint(data, 5),
    duration: decodeUint(data, 6),
    liquidationBonusBps: decodeUint(data, 7),
    active: decodeBool(data, 8),
    currentPrice,
  };
}

function renderAuctions(auctions) {
  const pool = state.selectedPool;
  if (!auctions.length) {
    els.auctionList.className = "auction-list empty";
    els.auctionList.textContent = "No active liquidation auctions in this pool.";
    return;
  }

  els.auctionList.className = "auction-list";
  els.auctionList.innerHTML = "";
  auctions.forEach((auction) => {
    const currentProtocolFee = liquidationProtocolFee(pool, auction, auction.currentPrice);
    const row = document.createElement("div");
    row.className = "auction-row";
    row.innerHTML = `
      <div><span>Borrower</span><strong>${auction.borrower}</strong></div>
      <div><span>Lot</span><strong>${formatUnits(auction.lot, pool.collateralDecimals)} ${pool.collateralSymbol}</strong></div>
      <div><span>Debt in auction</span><strong>${formatUnits(auction.liqDebt, pool.borrowDecimals)} ${pool.borrowSymbol}</strong></div>
      <div><span>Current price</span><strong>${formatUnits(auction.currentPrice, pool.borrowDecimals)} ${pool.borrowSymbol}</strong></div>
      <div><span>Bonus</span><strong>${bps(auction.liquidationBonusBps)}</strong></div>
      <div><span>Protocol fee</span><strong>${formatUnits(currentProtocolFee, pool.borrowDecimals)} ${pool.borrowSymbol}</strong></div>
      <form class="bid-form">
        <input name="amount" inputmode="decimal" placeholder="${formatUnits(auction.currentPrice, pool.borrowDecimals)}" />
        <button type="submit">Bid</button>
      </form>
    `;
    row.querySelector("form").addEventListener("submit", (event) => {
      event.preventDefault();
      bidAuction(auction.id, event.currentTarget.amount.value || formatUnits(auction.currentPrice, pool.borrowDecimals)).catch(handleError);
    });
    els.auctionList.appendChild(row);
  });
}

function liquidationProtocolFee(pool, auction, bidAmount) {
  const bpsValue = pool.liquidationProtocolFeeBps || 0n;
  if (bpsValue === 0n) return 0n;

  const lotValue = auction.startPrice === 0n ? 0n : auction.startPrice + 1n;
  if (lotValue <= bidAmount) return 0n;

  return ((lotValue - bidAmount) * bpsValue) / 10000n;
}

async function bidAuction(auctionId, amountInput) {
  const pool = state.selectedPool;
  if (!pool) throw new Error("Select a pool first.");
  if (!state.account) await connect();
  const amount = parseUnits(amountInput, pool.borrowDecimals);
  const auction = await readAuction(pool, auctionId);
  const protocolFee = liquidationProtocolFee(pool, auction, amount);
  await ensureAllowance(pool.borrowToken, pool.address, amount + protocolFee);
  await send(pool.address, encodeCall(selectors.pool.bid, [encodeUint(auctionId), encodeUint(amount)]));
  await Promise.all([refreshSelectedPoolMetrics(), loadBalances(), loadAuctions()]);
}

async function submitAction(form) {
  const pool = state.selectedPool;
  if (!pool) throw new Error("Select a pool first.");
  const action = form.dataset.action;
  const amountInput = form.amount.value;
  const tokenDecimals = action === "depositCollateral" || action === "withdrawCollateral" ? pool.collateralDecimals : pool.borrowDecimals;
  const amount = parseUnits(amountInput, tokenDecimals);
  if (!state.account) await connect();

  const approvals = {
    depositCollateral: pool.collateralToken,
    depositSupply: pool.borrowToken,
    repay: pool.borrowToken,
  };
  if (approvals[action]) {
    await ensureAllowance(approvals[action], pool.address, amount);
  }

  const selector = selectors.pool[action];
  if (!selector) throw new Error(`Unsupported action: ${action}`);
  await send(pool.address, encodeCall(selector, [encodeUint(amount)]));
  form.reset();
  await Promise.all([refreshSelectedPoolMetrics(), loadBalances(), loadAuctions()]);
}

function setBusy(isBusy) {
  state.busy = isBusy;
  document.querySelectorAll("button").forEach((button) => {
    if (button.id !== "connectBtn") button.disabled = isBusy;
  });
}

async function runTask(task) {
  if (state.busy) return;
  setBusy(true);
  try {
    await task();
  } catch (error) {
    handleError(error);
  } finally {
    setBusy(false);
  }
}

function handleError(error) {
  console.error(error);
  showToast(error?.message || String(error), true);
}

els.connectBtn.addEventListener("click", () => runTask(connect));
els.switchChainBtn.addEventListener("click", () => runTask(switchChain));
els.loadPoolsBtn.addEventListener("click", () => runTask(loadPools));
els.refreshBtn.addEventListener("click", () => runTask(async () => {
  await loadPools();
}));
els.refreshAuctionsBtn.addEventListener("click", () => runTask(loadAuctions));
document.querySelectorAll(".action-card").forEach((form) => {
  form.addEventListener("submit", (event) => {
    event.preventDefault();
    runTask(() => submitAction(form));
  });
});

if (window.ethereum) {
  window.ethereum.request({ method: "eth_accounts" }).then((accounts) => {
    state.account = accounts[0] || "";
    return window.ethereum.request({ method: "eth_chainId" });
  }).then((chainId) => {
    state.chainId = chainId;
    renderWallet();
    renderFactory();
    if (configuredFactory()) loadPools().catch(handleError);
  }).catch(() => renderWallet());

  window.ethereum.on?.("accountsChanged", (accounts) => {
    state.account = accounts[0] || "";
    renderWallet();
    if (state.selectedPool) loadBalances().catch(handleError);
  });

  window.ethereum.on?.("chainChanged", (chainId) => {
    state.chainId = chainId;
    renderWallet();
    renderFactory();
    loadPools().catch(handleError);
  });
}

renderChainOptions();
renderWallet();
renderFactory();
