const { ethers } = require("ethers");
const { EthereumProvider } = require("@walletconnect/ethereum-provider");
const QRCode = require("qrcode-terminal");
const fs = require("fs");
const path = require("path");

const contractArtifactPath = path.join(__dirname, "out/USAVerticalGrowDAO.sol/USAVerticalGrowDAO.json");
if (!fs.existsSync(contractArtifactPath)) {
    console.error("Error: Contract artifact not found. Please run 'forge build' first.");
    process.exit(1);
}
const contractArtifact = JSON.parse(fs.readFileSync(contractArtifactPath, "utf8"));

async function main() {
    console.log("============================================");
    console.log("USA Vertical Grow DAO - Arbitrum One Deploy");
    console.log("============================================");
    console.log("");
    console.log("Initializing WalletConnect session for Arbitrum One (Chain ID: 42161)...");

    const wcProvider = await EthereumProvider.init({
        projectId: "3a8170812b534d0ff9d794f19a901d64",
        chains: [42161],
        rpcMap: { 42161: "https://arb1.arbitrum.io/rpc" },
        metadata: {
            name: "USA Vertical Grow DAO Deployment",
            description: "Off-Grid PQC DAO Deployment on Arbitrum One",
            url: "https://obscura.network",
            icons: ["https://avatars.githubusercontent.com/u/37784886"]
        },
        showQrModal: false
    });

    // Work around @walletconnect/ethereum-provider v2.23.x: a chainChanged
    // session event during connect calls switchEthereumChain() before the
    // universal provider has initialized its RPC providers, crashing with
    // "Cannot read properties of undefined (reading 'request')".
    // MetaMask Mobile also does not support wallet_switchEthereumChain over
    // WalletConnect. Track the chain locally and validate it explicitly below.
    wcProvider.setChainId = function (chain) {
        if (typeof chain === "string" && chain.startsWith("eip155:")) {
            this.chainId = Number(chain.split(":")[1]);
        }
    };

    wcProvider.on("display_uri", (uri) => {
        console.log("\n==================================================================");
        console.log("SCAN THIS QR CODE IN METAMASK MOBILE (Arbitrum One / Chain ID 42161)");
        console.log("==================================================================\n");
        QRCode.generate(uri, { small: true }, (qr) => {
            console.log(qr);
        });
        console.log("\nDirect WalletConnect URI Link:\n" + uri + "\n");
    });

    console.log("Connecting to WalletConnect relay network...");
    await wcProvider.connect();
    console.log("WalletConnect session established.");

    // Request accounts
    console.log("\nRequesting MetaMask account approval...");
    console.log("IMPORTANT: Make sure MetaMask is on ARBITRUM ONE (Chain ID 42161) before approving.");
    let addrs;
    try {
        addrs = await wcProvider.enable();
        console.log("Accounts:", addrs);
    } catch (e) {
        console.error("enable() failed:", e.message);
        console.error("Ensure MetaMask is on Arbitrum One (42161) and approve the connection.");
        await wcProvider.disconnect();
        process.exit(1);
    }

    // Verify chain and get signer
    console.log("\nVerifying chain is Arbitrum One (42161)...");
    let signer, deployerAddress, chainId;
    try {
        chainId = Number(await wcProvider.request({ method: "eth_chainId" }));
        console.log("Chain ID detected:", chainId, "(expected: 42161)");

        if (chainId !== 42161) {
            console.error("FATAL: MetaMask is on chain", chainId, ", not Arbitrum One (42161).");
            console.error("Switch MetaMask to Arbitrum One (RPC https://arb1.arbitrum.io/rpc, Chain ID 42161), then rerun node deploy.js.");
            await wcProvider.disconnect();
            process.exit(1);
        }
        console.log("Confirmed: On Arbitrum One (42161).");

        const provider = new ethers.BrowserProvider(wcProvider);
        signer = await provider.getSigner();
        deployerAddress = await signer.getAddress();
        console.log("Deployer address:", deployerAddress);
    } catch (e) {
        console.error("Could not verify chain or get signer:", e.message);
        console.error("Ensure MetaMask is on Arbitrum One (42161) before scanning.");
        await wcProvider.disconnect();
        process.exit(1);
    }

    // Hardcoded deployment parameters (no user input needed)
    const arbitrumDAIAddress = "0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1";
    const gasLimit = 5000000; // paid in Arbitrum One ETH

    console.log("\nDeploying USAVerticalGrowDAO to Arbitrum One...");
    console.log("Hardcoded gas limit:", gasLimit, "(paid in Arbitrum One ETH)");
    console.log("Hardcoded constructor args: arbitrumDAI =", arbitrumDAIAddress, ", admin =", deployerAddress);
    console.log("\nSending contract deployment transaction (approve gas payment in MetaMask)...");

    const factory = new ethers.ContractFactory(
        contractArtifact.abi,
        contractArtifact.bytecode.object,
        signer
    );

    const contract = await factory.deploy(arbitrumDAIAddress, deployerAddress, { gasLimit });

    const txResponse = contract.deploymentTransaction();
    console.log("Transaction Hash:", txResponse.hash);
    console.log("Waiting for block confirmation on Arbitrum One...");

    await contract.waitForDeployment();
    const contractAddress = await contract.getAddress();

    console.log("\n============================================");
    console.log("Deployment Successful on Arbitrum One!");
    console.log("USAVerticalGrowDAO Address:", contractAddress);
    console.log("============================================\n");
    console.log("Hardcoded in contract:");
    console.log("  OBS token:           0x57f77AeD5605Be539C055A56fB267D38d794Ec4A");
    console.log("  PqcwotsVerifier:     0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588");
    console.log("  PQC verifier:        0x13C5E242e0dE4edB17Eba6eB466Fb8Cda6440c92");
    console.log("  Iskon Temple (50%):  0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e");
    console.log("  Update wallet:       0xaF570ce3b32D765b1236635B0f541a7487A1fB8e");
    console.log("  Arbitrum DAI:        0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1");
    console.log("");

    await wcProvider.disconnect();
    process.exit(0);
}

main().catch((error) => {
    console.error("Deployment failed:", error);
    process.exit(1);
});
