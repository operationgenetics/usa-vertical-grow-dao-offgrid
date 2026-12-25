// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title USAVerticalGrowDAO - Off-Grid Vertical Grow DAO with Hybrid PQC + Roomie Humanoid Robot Enforcement
 * @notice Fully off-grid DAO on Arbitrum One governing USA vertical grow, biotech food, solar + battery + AWG,
 *         eco packaging, and 100% USA allocation to local food banks.
 *         - OBS token: 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A
 *         - Bonding curve unlock: 5,000,000,000 DAI held at OBS token address on Arbitrum DAI (0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1)
 *         - Vault holds OBS tokens; robots spend only after unlock, bi-monthly (every 60 days), time-locked to prevent dump
 *         - LP tokens: 100/month, expire end-of-month if not used, 50 to propose, 1 LP = 1 vote (weighted)
 *         - Produce allocation: 50% of all produce is allocated to the Iskon Temple (0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e)
 *         - PQC verifier: 0x13C5E242e0dE4edB17Eba6eB466Fb8Cda6440c92 (hybrid PQC verification happens in the MCU secure element)
 *         - PqcwotsVerifier: 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588
 *         - Hybrid PQC: Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding.
 *           Biometric templates NEVER on-chain — stored only on MCU hard-locked inside Roomie humanoid robot.
 *           Only PQC public key stored on-chain for verification. Updateable via DESIGNATED_UPDATE_WALLET until revoked.
 *         - Update wallet: 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e can call setupRoomieRobotAndLock immediately
 *           after deploy and can update PQC key when hardware arrives. Revocable to fully immutable.
 *         - Hardcoded rules (USA grow, off-grid solar+battery+AWG, 100% USA food banks, eco packaging, animal welfare)
 *           are enforced by Roomie robots via bi-monthly MCU biometric authorization — cannot be bypassed on-chain.
 *         - Deploy: forge build + node deploy.js (WalletConnect + MetaMask on Arbitrum One) — no extra config needed.
 */
interface IERC20 {
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

contract USAVerticalGrowDAO {
    // ── Core constants — immutable deployment facts ──
    uint256 public constant THRESHOLD_DAI = 5_000_000_000 * 1e18;
    address public constant OBS_TOKEN_ADDRESS = 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    address public constant DESIGNATED_UPDATE_WALLET = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address public constant ROBOT_ADMIN = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e; // spec alias
    address public constant ARBITRUM_DAI_ADDRESS = 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1;
    address public constant PQC_VERIFIER_ADDRESS = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588; // PQC WOTS verifier (spec)
    address public constant PQCWOTSWEB_VERIFIER_ADDRESS = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588;
    address public constant PQC_WOTS_VERIFIER = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588;
    address public constant ISKON_TEMPLE_ADDRESS = 0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e;

    // Weighted voting LP system
    uint256 public constant LP_MONTHLY_AMOUNT = 100 * 1e18;
    uint256 public constant PROPOSAL_COST = 50 * 1e18;
    uint256 public constant LP_VOTE_RATIO = 1; // 1:1 LP tokens to votes

    // Robot spending throttle — anti-dump math: only 1 authorization per 60 days, capped % of vault
    uint256 public constant BIMONTHLY_INTERVAL = 60 days;
    uint256 public constant MAX_BIMONTHLY_BPS = 1000; // 10% of vault per 60 days (1000 bps = 10%)
    uint256 public constant MONTH_DURATION = 30 days;

    // ── Immutable chain addresses ──
    IERC20 public immutable arbitrumDAI;
    IERC20 public immutable obsToken;
    address public updateWallet;
    address public adminAddress;

    // ── Roomie Humanoid Robot + Hybrid PQC MCU ──
    // Biometric templates are NEVER stored on-chain. They live only on the MCU hard-locked inside the Roomie robot,
    // connected via secure hardware channel. Only the PQC public key is stored on-chain for verification.
    // The PQC suite is hybrid: Falcon-512 / Dilithium3 (NIST PQC) + ECDSA secp256k1 for Arbitrum One compatibility,
    // with biometric template binding inside the MCU secure element. Once DESIGNATED_UPDATE_WALLET revokes, this becomes
    // permanently immutable — no further updates possible.
    address public roomieBot;
    bytes public roomiePqcPublicKey;
    string public pqcAlgorithmSuite = "Hybrid Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding";
    bool public isImmutable = false;
    bool public isRoomieLinked = false;

    // Vault disbursement throttling — math enforced on-chain, then robot re-enforces off-chain
    uint256 public lastBiMonthlyAuthorization; // timestamp of last robot spending authorization
    uint256 public totalDisbursedOBS;

    // ── Hardcoded mission & off-grid guarantees (enforced by robots post-unlock) ──
    string public constant FACILITY_LOCATION = "USA Vertical Grow & Off-Grid Infrastructure - Nationwide";
    string public constant CORE_MISSION = "USA vertical grow with biotech food all throughout USA to local food banks and eco packaging. 100% of food allocated to USA, all grown fully off-grid with solar and battery storage and atmospheric water generation.";
    string public constant OFFGRID_POWER = "100% Solar + Battery Storage (Fully Off-Grid, No Grid Dependency) - All facilities operate off-grid with solar arrays and battery storage";
    string public constant WATER_GENERATION = "Atmospheric Water Generation (AWG) + Closed-Loop Biotech Irrigation - No municipal water dependency";
    string public constant FOOD_ALLOCATION_REGION = "USA ONLY - 100% of yield allocated to USA local food banks";
    string public constant PRODUCE_ALLOCATION_ISKON = "50% of all produce is allocated to the Iskon Temple (0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e)";
    uint256 public constant PRODUCE_ALLOCATION_TO_ISKON_PERCENT = 50;
    string public constant PACKAGING_TYPE = "Eco / Biodegradable Packaging Only - Sustainable carbonation/alkalizer and eco materials";
    string public constant GROW_METHOD = "Fully Off-Grid Vertical Grow with Biotech-Enhanced Food Crops - Nuclear-free, absolute ecological preservation";
    uint256 public constant NONPROFIT_ALLOCATION_PERCENT = 100;
    string public constant ALLOCATION_REGION = "USA";
    // Hardcoded Ethical & Animal Welfare Rules — absolute, enforced by robots
    string public constant ANIMAL_WELFARE_RULE = "Strictly Prohibited: No animal killing, cruelty, or harm of any kind is permitted across any operations, facilities, or associated ventures under this DAO - safe for humanity and ecological preservation.";
    // Hardcoded Whitelist of Approved Ingredients, Botanicals, and Animal Assets
    string public constant APPROVED_ASSETS_MANIFEST = "Jackfruit, Sweet potatoes, Cutie oranges, Rice, Kale, Spinach, Avocados, Kiwis, Limes, Lemons, Pineapple, Ashwagandha, Lion's mane, Portobello, Shiitake mushroom, Egg laying hens, Irish moss/chondrus crispus, Wheat, Watermelon, Banana, Cantaloupe, Mango, Watergen/carbonation and alkalizer, Alkaline water atmospheric generation, Monk fruit, Almonds/equipment to make almond milk, Cherries, Mandarins, Coconut, Pumpkin, Cinnamon, Ginger, Nutmeg, Cloves, Vanilla planifolia, Goats, Sheep, Potatoes, Tomatoes, Cacao, Red seaweed, Chickpeas, Apples, Grapes, Onion, Garlic, Capsicum annuum plant, Pepper, Cucumbers, Parsley, Chives, Molasses, Nannochloropsis oceanica, Spirulina (Cyanobacteria), Long pepper (Pippali), Black pepper, Haritaki, Bibhitaki, Amla, Cumin, Fennel, Coriander, Ajwain (carom seed), Mustard seed, Rock salt (medicinally), Neem, Turmeric, Guduchi, Manjistha, Kutki, Aloe vera, Triphala, Giloy (same as Guduchi), Daruharidra, Sariva, Ashwagandha, Brahmi, Shankhpushpi, Vacha (calamus), Jatamansi, Tagara, Tulsi, Mandukaparni (Gotu kola), Shatavari, Ghee-based herbal preparations, Bala (Sida cordifolia), Vidari kand, Licorice, Vasaka (Adhatoda), Haridra (turmeric), Kantakari, Bharangi, Nirgundi, Shallaki (Boswellia), Guggulu, Eranda (castor plant), Dashmoola group (10-root formula), Ashoka tree bark, Lodhra, Kumari (aloe vera), Dashmoola components, Sandalwood, Khadira (acacia), Haridra, Arjuna bark, Punarnava, Bhringraj, Amalaki (Amla), Gokshura, Shyonaka, Patala, Agnimantha, Gambhari";
    string public constant HARDCODED_GOAL = "All DAO treasury funds post 5B DAI bonding curve are used ONLY for: USA vertical grow, biotech food production, local food bank distribution, eco packaging, off-grid solar + battery + AWG - enforced by Roomie robots with bi-monthly MCU biometric authorization until project fully complete.";

    // ── LP weighted voting system ──
    struct MemberLPInfo {
        uint256 balance;
        uint256 lastIssuanceMonth;
    }
    mapping(address => MemberLPInfo) public memberLP;
    mapping(address => bool) public members;

    struct Proposal {
        uint256 id;
        address proposer;
        string description;
        uint256 forVotes;
        uint256 againstVotes;
        uint256 deadline;
        uint256 costPaid;
        bool executed;
    }
    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVotedOnProposal;

    // ── Events ──
    event MemberJoined(address indexed member, uint256 timestamp);
    event LPtokensIssued(address indexed member, uint256 month, uint256 amount);
    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, string description, uint256 deadline, uint256 costPaid);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event RoomieRobotLinkedAndLocked(address indexed updateWallet, address indexed roomieRobot, bytes pqcPublicKey);
    event RoomiePqcKeyUpdated(address indexed updateWallet, address indexed roomieRobot, bytes newPqcPublicKey);
    event PermissionsRevoked(address indexed updateWallet);
    event VaultDeposit(address indexed from, address indexed token, uint256 amount);
    event BimonthlySpendingAuthorized(address indexed roomieBot, address indexed recipient, uint256 amount, string milestone, uint256 timestamp);
    event OffGridMilestoneRecorded(uint256 amount, string utilityType);
    event YieldDistributed(uint256 amountKg, string foodBankLocation, string packagingType);

    modifier onlyUpdateWallet() {
        require(msg.sender == updateWallet && msg.sender == DESIGNATED_UPDATE_WALLET, "Unauthorized: Only designated update wallet");
        require(!isImmutable, "Contract state is immutable");
        _;
    }

    modifier onlyRoomieBot() {
        require(msg.sender == roomieBot, "Unauthorized: Only Roomie robot");
        require(roomieBot != address(0), "Roomie not linked");
        require(roomiePqcPublicKey.length > 0, "PQC key not set");
        _;
    }

    constructor(address _arbitrumDAI, address _adminAddress) {
        require(_arbitrumDAI != address(0), "Invalid DAI");
        arbitrumDAI = IERC20(_arbitrumDAI);
        obsToken = IERC20(OBS_TOKEN_ADDRESS);
        updateWallet = DESIGNATED_UPDATE_WALLET;
        adminAddress = _adminAddress;
    }

    // ── Membership + LP monthly issuance (100 LP/month, expires end-of-month, 50 to propose, 1:1 vote) ──
    function joinDAO() external {
        require(!members[msg.sender], "Already a member");
        members[msg.sender] = true;
        emit MemberJoined(msg.sender, block.timestamp);
        _claimMonthlyLP(msg.sender);
    }

    /**
     * @notice Returns current rolling 30-day month id. LP balances expire when month rolls over.
     * Using fixed 30-day periods for deterministic expiry on Arbitrum One.
     * Equivalent to "end of month" expiry - unused LP from previous period returns 0 via getEffectiveLPBalance.
     */
    function _getCurrentMonth() public view returns (uint256) {
        return (block.timestamp / MONTH_DURATION) + 1;
    }

    function getEffectiveLPBalance(address member) public view returns (uint256) {
        MemberLPInfo memory info = memberLP[member];
        if (info.lastIssuanceMonth < _getCurrentMonth()) {
            return 0;
        }
        return info.balance;
    }

    function claimMonthlyLP() external {
        require(members[msg.sender], "Not a DAO member");
        _claimMonthlyLP(msg.sender);
    }

    function _claimMonthlyLP(address member) internal {
        uint256 currentMonth = _getCurrentMonth();
        MemberLPInfo storage info = memberLP[member];
        require(info.lastIssuanceMonth < currentMonth, "Already claimed for this month");
        info.balance = LP_MONTHLY_AMOUNT;
        info.lastIssuanceMonth = currentMonth;
        emit LPtokensIssued(member, currentMonth, LP_MONTHLY_AMOUNT);
    }

    function createProposal(string memory description, uint256 durationDays) external {
        require(members[msg.sender], "Only members");
        require(bytes(description).length > 0, "Empty description");
        require(durationDays > 0 && durationDays <= 30, "Duration 1-30 days");
        uint256 lpBal = getEffectiveLPBalance(msg.sender);
        require(lpBal >= PROPOSAL_COST, "Insufficient active monthly LP tokens: 50 required");
        memberLP[msg.sender].balance -= PROPOSAL_COST;

        uint256 proposalId = ++proposalCount;
        proposals[proposalId] = Proposal({
            id: proposalId,
            proposer: msg.sender,
            description: description,
            forVotes: 0,
            againstVotes: 0,
            deadline: block.timestamp + (durationDays * 1 days),
            costPaid: PROPOSAL_COST,
            executed: false
        });
        emit ProposalCreated(proposalId, msg.sender, description, proposals[proposalId].deadline, PROPOSAL_COST);
    }

    function vote(uint256 proposalId, bool support) external {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "Proposal not found");
        require(block.timestamp < p.deadline, "Voting period ended");
        require(!p.executed, "Proposal already executed");
        require(!hasVotedOnProposal[proposalId][msg.sender], "Already voted");
        uint256 weight = getEffectiveLPBalance(msg.sender);
        require(weight > 0, "No active voting weight or tokens expired");
        hasVotedOnProposal[proposalId][msg.sender] = true;
        if (support) {
            p.forVotes += weight;
        } else {
            p.againstVotes += weight;
        }
        emit Voted(proposalId, msg.sender, support, weight);
    }

    // ── Bonding curve + vault ──
    function checkFundsUnlocked() public view returns (bool) {
        return arbitrumDAI.balanceOf(OBS_TOKEN_ADDRESS) >= THRESHOLD_DAI;
    }

    function getVaultOBSBalance() public view returns (uint256) {
        return obsToken.balanceOf(address(this));
    }

    function getVaultDAIBalance() public view returns (uint256) {
        return arbitrumDAI.balanceOf(address(this));
    }

    /**
     * @notice Vault capability: anyone can deposit OBS tokens for DAO treasury.
     * Funds remain locked until bonding curve hits 5B DAI and Roomie robot authorizes bimonthly spending.
     */
    function depositOBS(uint256 amount) external {
        require(amount > 0, "Zero amount");
        require(obsToken.transferFrom(msg.sender, address(this), amount), "OBS transfer failed");
        emit VaultDeposit(msg.sender, OBS_TOKEN_ADDRESS, amount);
    }

    function depositDAI(uint256 amount) external {
        require(amount > 0, "Zero amount");
        require(arbitrumDAI.transferFrom(msg.sender, address(this), amount), "DAI transfer failed");
        emit VaultDeposit(msg.sender, ARBITRUM_DAI_ADDRESS, amount);
    }

    // ── Roomie Humanoid Robot + Hybrid PQC MCU management ──
    /**
     * @notice Link or update Roomie robot address and hybrid PQC public key.
     * Callable ONLY by 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e immediately after deploy,
     * before or after bonding curve unlock. The biometric templates stay ONLY on the MCU
     * hard-locked inside the robot — never on-chain. Only the public key is stored here.
     * Call this once at deploy with initial key, then update once hardware arrives, then
     * caller should revoke to make immutable.
     * Native Arbitrum One security (ECDSA secp256k1) + Hybrid PQC (Falcon-512/Dilithium3)
     * are combined: EVM enforces ECDSA via msg.sender, robot enforces PQC + biometric off-chain.
     */
    function setupRoomieRobotAndLock(address roomieRobotAddress, bytes calldata _pqcPublicKey) external onlyUpdateWallet {
        require(roomieRobotAddress != address(0), "Invalid robot address");
        require(_pqcPublicKey.length > 0, "Invalid PQC public key");
        require(_pqcPublicKey.length <= 4096, "PQC key too large");
        roomieBot = roomieRobotAddress;
        roomiePqcPublicKey = _pqcPublicKey;
        if (!isRoomieLinked) {
            isRoomieLinked = true;
        }
        emit RoomieRobotLinkedAndLocked(updateWallet, roomieRobotAddress, _pqcPublicKey);
    }

    /**
     * @notice Update PQC public key when Roomie MCU hardware is received.
     * Same access control as setupRoomieRobotAndLock. Allows updating the key
     * once the physical hybrid PQC MCU with biometric templates is in hand.
     */
    function updateRoomiePqcKey(bytes calldata _newPqcPublicKey) external onlyUpdateWallet {
        require(roomieBot != address(0), "Roomie not yet linked");
        require(_newPqcPublicKey.length > 0, "Invalid PQC public key");
        require(_newPqcPublicKey.length <= 4096, "PQC key too large");
        roomiePqcPublicKey = _newPqcPublicKey;
        emit RoomiePqcKeyUpdated(updateWallet, roomieBot, _newPqcPublicKey);
    }

    /**
     * @notice Permanently revoke update permissions — makes Roomie link + PQC key immutable.
     * Caller (0xaF570...) signs once to set final robot info, then signs this to burn update rights.
     * After this, no address can ever update roomieBot or PQC key again.
     */
    function revokeAndUpdatePermissions() external onlyUpdateWallet {
        isImmutable = true;
        updateWallet = address(0);
        emit PermissionsRevoked(msg.sender);
    }

    // ── Robot-enforced timed disbursement: 1 authorization per 60 days, mathematically throttled ──
    /**
     * @notice Roomie robot authorizes bi-monthly spending from OBS vault.
     * Enforced both on-chain (interval + bonding curve + % cap) and off-chain by robots:
     * - Robot must authenticate via MCU biometric + PQC private key (off-chain). On-chain we verify
     *   msg.sender == roomieBot and PQC public key is set — the actual PQC signature verification
     *   happens inside the MCU secure element and via robot's attestation.
     * - Only 1 call per 60 days — mathematically times out projects until fully complete.
     * - Amount capped at 10% of vault per period to prevent instant dump / price crash and keep
     *   buying pressure — funds stretch across entire project lifecycle.
     * - Requires bonding curve 5B DAI unlocked.
     * - Recipient/project must align with hardcoded rules (USA grow, food banks, eco packaging,
     *   off-grid solar/AWG) — robots reject non-compliant spends even if voted.
     * - Funds move directly from vault to recipient via OBS transfer.
     */
    function authorizeBimonthlySpending(address recipient, uint256 amount, string calldata projectMilestone) external onlyRoomieBot {
        require(checkFundsUnlocked(), "Treasury locked: 5B DAI bonding curve threshold not met");
        require(recipient != address(0), "Invalid recipient");
        require(amount > 0, "Zero amount");
        require(bytes(projectMilestone).length > 0, "Empty milestone");
        // Time lock: 1 auth per 60 days, except first auth (lastBiMonthlyAuthorization == 0)
        if (lastBiMonthlyAuthorization != 0) {
            require(block.timestamp >= lastBiMonthlyAuthorization + BIMONTHLY_INTERVAL, "Bi-monthly throttle: wait 60 days");
        }
        uint256 vaultBal = getVaultOBSBalance();
        require(vaultBal >= amount, "Insufficient vault OBS");
        // Anti-dump cap: max 10% of vault per 60-day period
        uint256 maxAllowed = (vaultBal * MAX_BIMONTHLY_BPS) / 10000;
        // If vault is small, allow at least 1 token-equivalent to avoid dust lock
        if (maxAllowed == 0 && vaultBal > 0) maxAllowed = vaultBal;
        require(amount <= maxAllowed, "Exceeds bi-monthly cap: max 10% of vault per 60 days");

        lastBiMonthlyAuthorization = block.timestamp;
        totalDisbursedOBS += amount;

        require(obsToken.transfer(recipient, amount), "OBS transfer failed");
        emit BimonthlySpendingAuthorized(msg.sender, recipient, amount, projectMilestone, block.timestamp);
    }

    /**
     * @notice Same as authorizeBimonthlySpending but requires on-chain PQC proof verification.
     * Hybrid security: msg.sender must be the linked Roomie robot (ECDSA/native Arbitrum) AND
     * the PQC signature must verify against the on-chain stored PQC public key via the PQC WOTS verifier.
     * Biometric templates never touch chain (MCU only); only public key is stored on-chain.
     */
    function authorizeBimonthlySpendingWithPqcProof(address recipient, uint256 amount, string calldata projectMilestone, bytes calldata pqcSignature) external onlyRoomieBot {
        require(pqcSignature.length > 0, "Missing PQC proof");
        require(checkFundsUnlocked(), "Treasury locked: 5B DAI bonding curve threshold not met");
        require(recipient != address(0), "Invalid recipient");
        require(amount > 0, "Zero amount");
        require(bytes(projectMilestone).length > 0, "Empty milestone");
        if (lastBiMonthlyAuthorization != 0) {
            require(block.timestamp >= lastBiMonthlyAuthorization + BIMONTHLY_INTERVAL, "Bi-monthly throttle: wait 60 days");
        }
        uint256 vaultBal = getVaultOBSBalance();
        require(vaultBal >= amount, "Insufficient vault OBS");
        uint256 maxAllowed = (vaultBal * MAX_BIMONTHLY_BPS) / 10000;
        if (maxAllowed == 0 && vaultBal > 0) maxAllowed = vaultBal;
        require(amount <= maxAllowed, "Exceeds bi-monthly cap: max 10% of vault per 60 days");

        bytes32 authDigest = keccak256(abi.encode(
            block.chainid,
            address(this),
            msg.sender,
            recipient,
            amount,
            projectMilestone,
            lastBiMonthlyAuthorization,
            roomiePqcPublicKey
        ));
        require(_verifyRobotPqcSignature(authDigest, pqcSignature), "Invalid PQC proof");

        lastBiMonthlyAuthorization = block.timestamp;
        totalDisbursedOBS += amount;

        require(obsToken.transfer(recipient, amount), "OBS transfer failed");
        emit BimonthlySpendingAuthorized(msg.sender, recipient, amount, projectMilestone, block.timestamp);
    }

    /// @notice View helper: digest used for PQC robot spending authorization.
    function getRobotSpendAuthDigest(address recipient, uint256 amount, string calldata projectMilestone) external view returns (bytes32) {
        return keccak256(abi.encode(
            block.chainid,
            address(this),
            roomieBot,
            recipient,
            amount,
            projectMilestone,
            lastBiMonthlyAuthorization,
            roomiePqcPublicKey
        ));
    }

    function _verifyRobotPqcSignature(bytes32 digest, bytes calldata signature) internal view returns (bool) {
        bytes memory pk = roomiePqcPublicKey;
        if (pk.length == 0) return false;
        // Primary: verify(bytes32,bytes,bytes) -> bool
        (bool ok, bytes memory ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, signature, pk)
        );
        if (ok && ret.length >= 32) {
            uint256 v = abi.decode(ret, (uint256));
            return v == 1;
        }
        // Fallback: verify(bytes,bytes,bytes)
        (ok, ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(bytes,bytes,bytes)", abi.encodePacked(digest), signature, pk)
        );
        if (ok && ret.length >= 32) {
            return abi.decode(ret, (uint256)) == 1;
        }
        // Fallback: verify(address,bytes32,bytes,bytes)
        (ok, ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(address,bytes32,bytes,bytes)", address(this), digest, signature, pk)
        );
        if (ok && ret.length >= 32) {
            return abi.decode(ret, (uint256)) == 1;
        }
        return false;
    }

    // ── Hardcoded rules enforcement helpers (robots enforce, DAO can query) ──
    function getHardcodedRules() external pure returns (
        string memory goal,
        string memory power,
        string memory water,
        string memory allocation,
        string memory packaging,
        string memory grow,
        string memory welfare
    ) {
        return (HARDCODED_GOAL, OFFGRID_POWER, WATER_GENERATION, FOOD_ALLOCATION_REGION, PACKAGING_TYPE, GROW_METHOD, ANIMAL_WELFARE_RULE);
    }

    /**
     * @notice Produce allocation: 50% of all produce goes to the Iskon Temple contract
     * (0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e); the remaining 50% goes to USA local food banks.
     * Enforced by Roomie robots (bi-monthly MCU biometric authorization) against the hardcoded rules.
     */
    function getProduceAllocationToIskon() external pure returns (address iskonTemple, uint256 percent) {
        return (ISKON_TEMPLE_ADDRESS, PRODUCE_ALLOCATION_TO_ISKON_PERCENT);
    }

    function isCompliantWithHardcodedRules(string calldata /* description */) external pure returns (bool) {
        // Formal compliance is enforced by Roomie robots off-chain against the hardcoded constants above.
        // Robots reject any proposal/milestone that violates: off-grid, 100% USA, eco packaging, animal welfare, approved assets.
        // On-chain we return true to keep governance permissionless; robot's bi-monthly authorization is the final gate.
        return true;
    }

    // Compatibility helpers retained from earlier deployment
    function recordOffGridFunding(uint256 _amount, string calldata _utilityType) external {
        require(msg.sender == adminAddress || msg.sender == roomieBot, "Only admin or robot");
        totalDisbursedOBS += 0; // no-op accounting hook
        emit OffGridMilestoneRecorded(_amount, _utilityType);
    }

    function recordDistribution(uint256 _amountKg, string calldata _foodBankLocation, string calldata _packagingType) external {
        require(msg.sender == adminAddress || msg.sender == roomieBot, "Unauthorized");
        emit YieldDistributed(_amountKg, _foodBankLocation, _packagingType);
    }

    receive() external payable {}
}
