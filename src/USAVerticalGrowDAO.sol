// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title USAVerticalGrowDAO - Off-Grid Vertical Grow DAO with Hybrid PQC + Roomie Humanoid Robot Enforcement
 * @notice Fully off-grid DAO on Arbitrum One governing USA vertical grow, biotech food, solar + battery + AWG,
 *         eco packaging, and 100% USA allocation to local food banks.
 *         - OBS token: 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A (vault receives/holds/spends OBS)
 *         - Bonding curve unlock: 5,000,000,000 DAI raised on OBS bonding curve (totalDaiCollected() then daiReserve())
 *         - PQC WOTS verifier: 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588 (on-chain hybrid PQC proof verification)
 *         - Hybrid security: ECDSA tx sender authorization (robot/admin) AND on-chain PQC proof verification
 *           against stored public key material. Biometric templates NEVER on-chain (MCU only).
 *         - LP: 100/month, expires end of month (epoch) if not used, 50 to propose, 1 LP = 1 vote.
 *         - Robot/admin setup updatable after deploy by 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e; revocable to immutable.
 *         - Project/tranche model: 1 robot/PQC authorization per 60 days, budget-capped tranches, completion tracked.
 *         - Zero-arg constructor. Deploy: forge build + node deploy.js (WalletConnect + MetaMask on Arbitrum One).
 */
interface IERC20 {
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

interface IPQCVerifier {
    // Common verifier shapes; contract tries these via staticcall.
    function verify(bytes32 digest, bytes calldata signature, bytes calldata publicKey) external view returns (bool);
}

contract USAVerticalGrowDAO {
    // ── Core constants — immutable deployment facts (spec hardcoded) ──
    uint256 public constant THRESHOLD_DAI = 5_000_000_000 * 1e18;
    address public constant OBS_TOKEN_ADDRESS = 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    address public constant DESIGNATED_UPDATE_WALLET = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address public constant ROBOT_ADMIN = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address public constant ARBITRUM_DAI_ADDRESS = 0xDA10009cBd5D07dd0CeCc66161FC93D7c9000da1;
    address public constant PQC_VERIFIER_ADDRESS = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588;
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

    // ── Immutable chain addresses (hardcoded, zero-arg constructor) ──
    IERC20 public immutable arbitrumDAI;
    IERC20 public immutable obsToken;
    address public updateWallet;
    address public adminAddress;

    // ── Roomie Humanoid Robot + Hybrid PQC MCU ──
    // Biometric templates are NEVER stored on-chain. They live only on the MCU hard-locked inside the Roomie robot.
    // Only the PQC public key is stored on-chain for verification.
    // Hybrid: Falcon-512 / Dilithium3 (NIST PQC) + ECDSA secp256k1, with biometric template binding inside MCU.
    // Once DESIGNATED_UPDATE_WALLET revokes, this becomes permanently immutable.
    address public roomieBot;
    bytes public roomiePqcPublicKey;
    string public pqcAlgorithmSuite = "Hybrid Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding";
    bool public isImmutable = false;
    bool public isRoomieLinked = false;

    // Vault disbursement throttling — math enforced on-chain, then robot re-enforces off-chain
    uint256 public lastBiMonthlyAuthorization;
    uint256 public totalDisbursedOBS;

    // ── Hardcoded mission & off-grid guarantees (enforced by robots post-unlock) ──
    string public constant FACILITY_LOCATION = "USA Vertical Grow & Off-Grid Infrastructure - Nationwide";
    string public constant CORE_MISSION = "USA vertical grow with biotech food all throughout USA to local food banks and eco packaging. 100% of food allocated to USA, all grown fully off-grid with solar and battery storage and atmospheric water generation.";
    string public constant OFFGRID_POWER = "100% Offgrid Solar + Battery Storage (Fully Off-Grid, No Grid Dependency) - All facilities operate off-grid with solar arrays and battery storage";
    string public constant WATER_GENERATION = "Offgrid Vertical farm alkaline water atmospheric generation / Watergen / carbonation and alkalizer (AWG) + Closed-Loop Biotech Irrigation - No municipal water dependency";
    string public constant FOOD_ALLOCATION_REGION = "USA ONLY - 100% of yield allocated to USA local food banks";
    string public constant PRODUCE_ALLOCATION_ISKON = "50% of all produce is allocated to the Iskon Temple (0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e)";
    uint256 public constant PRODUCE_ALLOCATION_TO_ISKON_PERCENT = 50;
    string public constant PACKAGING_TYPE = "Eco / Biodegradable Packaging Only - Sustainable carbonation/alkalizer and eco materials";
    string public constant GROW_METHOD = "Fully Off-Grid Vertical Grow with Biotech-Enhanced Food Crops - Nuclear-free, absolute ecological preservation";
    uint256 public constant NONPROFIT_ALLOCATION_PERCENT = 100;
    string public constant ALLOCATION_REGION = "USA";
    string public constant ANIMAL_WELFARE_RULE = "Strictly Prohibited: No animal killing, cruelty, or harm of any kind is permitted across any operations, facilities, or associated ventures under this DAO - safe for humanity and ecological preservation.";
    string public constant APPROVED_ASSETS_MANIFEST = "Jackfruit, Sweet potatoes, Cutie oranges, Rice, Kale, Spinach, Avocados, Kiwis, Limes, Lemons, Pineapple, Ashwagandha, Lion's mane, Portobello, Shiitake mushroom, Egg laying hens, Irish moss/chondrus crispus, Wheat, Watermelon, Banana, Cantaloupe, Mango, Watergen/carbonation and alkalizer, Vertical farm alkaline water atmospheric generation, Monk fruit, Almonds/equipment to make almond milk, Cherries, Mandarins, Coconut, Pumpkin, Cinnamon, Ginger, Nutmeg, Cloves, Vanilla planifolia, Goats, Sheep, Potatoes, Tomatoes, Cacao, Red seaweed, Chickpeas, Apples, Grapes, Onion, Garlic, Capsicum annuum plant, Pepper, Cucumbers, Parsley, Chives, Molasses, Nannochloropsis oceanica, Spirulina (Cyanobacteria), Long pepper (Pippali), Black pepper, Haritaki, Bibhitaki, Amla, Cumin, Fennel, Coriander, Ajwain (carom seed), Mustard seed, Rock salt (medicinally), Neem, Turmeric, Guduchi, Manjistha, Kutki, Aloe vera, Triphala, Giloy (same as Guduchi), Daruharidra, Sariva, Ashwagandha, Brahmi, Shankhpushpi, Vacha (calamus), Jatamansi, Tagara, Tulsi, Mandukaparni (Gotu kola), Shatavari, Ghee-based herbal preparations, Bala (Sida cordifolia), Vidari kand, Licorice, Vasaka (Adhatoda), Haridra (turmeric), Kantakari, Bharangi, Nirgundi, Shallaki (Boswellia), Guggulu, Eranda (castor plant), Dashmoola group (10-root formula), Ashoka tree bark, Lodhra, Kumari (aloe vera), Dashmoola components, Sandalwood, Khadira (acacia), Haridra, Arjuna bark, Punarnava, Bhringraj, Amalaki (Amla), Gokshura, Shyonaka, Patala, Agnimantha, Gambhari";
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
        uint256 projectId; // 0 = no project link
    }
    uint256 public proposalCount;
    mapping(uint256 => Proposal) public proposals;
    mapping(uint256 => mapping(address => bool)) public hasVotedOnProposal;

    // ── Project / milestone / tranche model (on-chain, robot-enforced) ──
    struct Project {
        uint256 id;
        string name;
        uint256 totalBudgetOBS;
        uint256 spentOBS;
        uint256 trancheCount;
        uint256 completedTranches;
        bool completed;
        bool exists;
    }
    struct Tranche {
        uint256 amount;
        string milestone;
        bool spent;
        uint256 spentAt;
        address recipient;
        uint256 proposalId; // governance proposal that approved this project/tranche plan
    }
    uint256 public projectCount;
    mapping(uint256 => Project) public projects;
    mapping(uint256 => mapping(uint256 => Tranche)) public projectTranches; // projectId => trancheIndex => Tranche
    mapping(uint256 => uint256) public projectApprovedProposalId; // projectId => proposalId

    // ── Events ──
    event MemberJoined(address indexed member, uint256 timestamp);
    event LPtokensIssued(address indexed member, uint256 month, uint256 amount);
    event ProposalCreated(uint256 indexed proposalId, address indexed proposer, string description, uint256 deadline, uint256 costPaid);
    event Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight);
    event ProposalExecuted(uint256 indexed proposalId, bool passed);
    event ProjectRegistered(uint256 indexed projectId, string name, uint256 totalBudgetOBS, uint256 trancheCount);
    event TrancheRegistered(uint256 indexed projectId, uint256 indexed trancheIndex, uint256 amount, string milestone);
    event ProjectProposalLinked(uint256 indexed projectId, uint256 indexed proposalId);
    event RoomieRobotLinkedAndLocked(address indexed updateWallet, address indexed roomieRobot, bytes pqcPublicKey);
    event RoomiePqcKeyUpdated(address indexed updateWallet, address indexed roomieRobot, bytes newPqcPublicKey);
    event PermissionsRevoked(address indexed updateWallet);
    event VaultDeposit(address indexed from, address indexed token, uint256 amount);
    event BimonthlySpendingAuthorized(address indexed roomieBot, address indexed recipient, uint256 amount, string milestone, uint256 timestamp);
    event TrancheSpent(uint256 indexed projectId, uint256 indexed trancheIndex, address indexed recipient, uint256 amount, string milestone);
    event ProjectCompleted(uint256 indexed projectId);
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

    constructor() {
        arbitrumDAI = IERC20(ARBITRUM_DAI_ADDRESS);
        obsToken = IERC20(OBS_TOKEN_ADDRESS);
        updateWallet = DESIGNATED_UPDATE_WALLET;
        adminAddress = DESIGNATED_UPDATE_WALLET;
    }
    // ── Membership + LP monthly issuance (100 LP/month, expires end-of-month, 50 to propose, 1:1 vote) ──
    function joinDAO() external {
        require(!members[msg.sender], "Already a member");
        members[msg.sender] = true;
        emit MemberJoined(msg.sender, block.timestamp);
        _claimMonthlyLP(msg.sender);
    }

    /// @notice Current rolling 30-day month id. LP balances expire when month rolls over.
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
            executed: false,
            projectId: 0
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

    /// @notice Execute a proposal after voting ends. Passed = forVotes > againstVotes and forVotes > 0.
    function executeProposal(uint256 proposalId) external {
        Proposal storage p = proposals[proposalId];
        require(p.id != 0, "Proposal not found");
        require(block.timestamp >= p.deadline, "Voting not ended");
        require(!p.executed, "Already executed");
        p.executed = true;
        bool passed = p.forVotes > p.againstVotes && p.forVotes > 0;
        emit ProposalExecuted(proposalId, passed);
        require(passed, "Proposal did not pass");
    }

    // ── Bonding curve + vault (real OBS bonding curve API) ──
    /// @notice Reads DAI raised from OBS bonding curve: totalDaiCollected() then daiReserve().
    function getBondingCurveDaiRaised() public view returns (uint256 raised) {
        (bool ok, bytes memory ret) = OBS_TOKEN_ADDRESS.staticcall(abi.encodeWithSignature("totalDaiCollected()"));
        if (ok && ret.length >= 32) {
            return abi.decode(ret, (uint256));
        }
        (ok, ret) = OBS_TOKEN_ADDRESS.staticcall(abi.encodeWithSignature("daiReserve()"));
        if (ok && ret.length >= 32) {
            return abi.decode(ret, (uint256));
        }
        return 0;
    }

    function checkFundsUnlocked() public view returns (bool) {
        return getBondingCurveDaiRaised() >= THRESHOLD_DAI;
    }

    function getVaultOBSBalance() public view returns (uint256) {
        return obsToken.balanceOf(address(this));
    }

    function getVaultDAIBalance() public view returns (uint256) {
        return arbitrumDAI.balanceOf(address(this));
    }

    /// @notice Vault receives and holds OBS tokens. Funds usable only after 5B DAI bonding curve unlock + robot/PQC auth.
    function depositOBS(uint256 amount) external {
        require(amount > 0, "Zero amount");
        require(obsToken.transferFrom(msg.sender, address(this), amount), "OBS transfer failed");
        emit VaultDeposit(msg.sender, OBS_TOKEN_ADDRESS, amount);
    }
    // ── Project / milestone / tranche registration (on-chain budget + completion tracking) ──
    function registerProject(
        string calldata name,
        uint256 totalBudgetOBS,
        uint256[] calldata trancheAmounts,
        string[] calldata trancheMilestones
    ) external onlyUpdateWallet returns (uint256 projectId) {
        require(bytes(name).length > 0, "Empty name");
        require(totalBudgetOBS > 0, "Zero budget");
        require(trancheAmounts.length > 0, "No tranches");
        require(trancheAmounts.length == trancheMilestones.length, "Length mismatch");
        uint256 sum;
        projectId = ++projectCount;
        Project storage p = projects[projectId];
        p.id = projectId;
        p.name = name;
        p.totalBudgetOBS = totalBudgetOBS;
        p.trancheCount = trancheAmounts.length;
        p.exists = true;
        for (uint256 i = 0; i < trancheAmounts.length; i++) {
            require(trancheAmounts[i] > 0, "Zero tranche");
            require(bytes(trancheMilestones[i]).length > 0, "Empty milestone");
            sum += trancheAmounts[i];
            projectTranches[projectId][i] = Tranche({
                amount: trancheAmounts[i],
                milestone: trancheMilestones[i],
                spent: false,
                spentAt: 0,
                recipient: address(0),
                proposalId: 0
            });
            emit TrancheRegistered(projectId, i, trancheAmounts[i], trancheMilestones[i]);
        }
        require(sum == totalBudgetOBS, "Tranche sum != budget");
        emit ProjectRegistered(projectId, name, totalBudgetOBS, trancheAmounts.length);
    }

    /// @notice Link an executed/passed proposal to a project (ties voting to spend authorization).
    function linkProjectProposal(uint256 projectId, uint256 proposalId) external {
        require(msg.sender == updateWallet || msg.sender == roomieBot, "Only admin or robot");
        Project storage p = projects[projectId];
        require(p.exists, "Project not found");
        Proposal storage prop = proposals[proposalId];
        require(prop.id != 0, "Proposal not found");
        require(prop.executed, "Proposal not executed");
        require(prop.forVotes > prop.againstVotes && prop.forVotes > 0, "Proposal not passed");
        projectApprovedProposalId[projectId] = proposalId;
        prop.projectId = projectId;
        emit ProjectProposalLinked(projectId, proposalId);
    }

    function getProject(uint256 projectId) external view returns (
        string memory name,
        uint256 totalBudgetOBS,
        uint256 spentOBS,
        uint256 trancheCount,
        uint256 completedTranches,
        bool completed,
        uint256 approvedProposalId
    ) {
        Project storage p = projects[projectId];
        require(p.exists, "Project not found");
        name = p.name;
        totalBudgetOBS = p.totalBudgetOBS;
        spentOBS = p.spentOBS;
        trancheCount = p.trancheCount;
        completedTranches = p.completedTranches;
        completed = p.completed;
        approvedProposalId = projectApprovedProposalId[projectId];
    }

    function getTranche(uint256 projectId, uint256 trancheIndex) external view returns (
        uint256 amount,
        string memory milestone,
        bool spent,
        uint256 spentAt,
        address recipient
    ) {
        Project storage p = projects[projectId];
        require(p.exists, "Project not found");
        require(trancheIndex < p.trancheCount, "Tranche not found");
        Tranche storage t = projectTranches[projectId][trancheIndex];
        return (t.amount, t.milestone, t.spent, t.spentAt, t.recipient);
    }

    // ── Roomie Humanoid Robot + Hybrid PQC MCU management ──
    /// @notice Link or update Roomie robot address and hybrid PQC public key. Only designated admin, revocable.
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

    /// @notice Update PQC public key when Roomie MCU hardware is received. Admin only, revocable.
    function updateRoomiePqcKey(bytes calldata _newPqcPublicKey) external onlyUpdateWallet {
        require(roomieBot != address(0), "Roomie not yet linked");
        require(_newPqcPublicKey.length > 0, "Invalid PQC public key");
        require(_newPqcPublicKey.length <= 4096, "PQC key too large");
        roomiePqcPublicKey = _newPqcPublicKey;
        emit RoomiePqcKeyUpdated(updateWallet, roomieBot, _newPqcPublicKey);
    }

    /// @notice Alias for spec compatibility.
    function updateDaoPqcPublicKey(bytes calldata _newPqcPublicKey) external onlyUpdateWallet {
        require(roomieBot != address(0), "Roomie not yet linked");
        require(_newPqcPublicKey.length > 0, "Invalid PQC public key");
        require(_newPqcPublicKey.length <= 4096, "PQC key too large");
        roomiePqcPublicKey = _newPqcPublicKey;
        emit RoomiePqcKeyUpdated(updateWallet, roomieBot, _newPqcPublicKey);
    }

    /// @notice Permanently revoke update permissions — makes config immutable.
    function revokeAndUpdatePermissions() external onlyUpdateWallet {
        isImmutable = true;
        updateWallet = address(0);
        emit PermissionsRevoked(msg.sender);
    }
    // ── Robot-enforced timed disbursement: 1 authorization per 60 days, project/tranche/budget/PQC enforced ──

    /// @notice Canonical: robot authorizes one project tranche every 60 days with on-chain PQC proof.
    /// Hybrid: ECDSA (msg.sender == roomieBot) AND on-chain PQC signature verification against stored public key.
    /// Biometric templates never on-chain (MCU only). Enforces 5B DAI unlock, 60-day interval, budget, completion.
    function authorizeProjectTranche(
        uint256 projectId,
        uint256 trancheIndex,
        address recipient,
        bytes calldata pqcSignature
    ) external onlyRoomieBot {
        _authorizeProjectTranche(projectId, trancheIndex, recipient, pqcSignature);
    }

    function _authorizeProjectTranche(
        uint256 projectId,
        uint256 trancheIndex,
        address recipient,
        bytes calldata pqcSignature
    ) internal {
        require(pqcSignature.length > 0, "Missing PQC proof");
        require(checkFundsUnlocked(), "Treasury locked: 5B DAI bonding curve threshold not met");
        require(recipient != address(0), "Invalid recipient");

        Project storage p = projects[projectId];
        require(p.exists, "Project not found");
        require(!p.completed, "Project already completed");
        require(trancheIndex < p.trancheCount, "Tranche not found");
        require(trancheIndex == p.completedTranches, "Must authorize next tranche in order");

        // Governance tie-in: project must have an executed, passed proposal linked
        uint256 approvedProposal = projectApprovedProposalId[projectId];
        require(approvedProposal != 0, "Project has no approved proposal");
        Proposal storage prop = proposals[approvedProposal];
        require(prop.executed && prop.forVotes > prop.againstVotes && prop.forVotes > 0, "Linked proposal not passed");

        Tranche storage t = projectTranches[projectId][trancheIndex];
        require(!t.spent, "Tranche already spent");
        require(t.amount > 0, "Zero tranche amount");
        require(p.spentOBS + t.amount <= p.totalBudgetOBS, "Exceeds project budget");

        // 60-day throttle: 1 authorization per 60 days (first allowed immediately after unlock/setup)
        if (lastBiMonthlyAuthorization != 0) {
            require(block.timestamp >= lastBiMonthlyAuthorization + BIMONTHLY_INTERVAL, "Bi-monthly throttle: wait 60 days");
        }

        uint256 vaultBal = getVaultOBSBalance();
        require(vaultBal >= t.amount, "Insufficient vault OBS");
        uint256 maxAllowed = (vaultBal * MAX_BIMONTHLY_BPS) / 10000;
        if (maxAllowed == 0 && vaultBal > 0) maxAllowed = vaultBal;
        require(t.amount <= maxAllowed, "Exceeds bi-monthly cap: max 10% of vault per 60 days");

        // On-chain PQC proof verification (hybrid)
        bytes32 digest = getProjectTrancheAuthDigest(projectId, trancheIndex, recipient, t.amount, t.milestone);
        require(_verifyRobotPqcSignature(digest, pqcSignature), "Invalid PQC proof");

        // Effects
        lastBiMonthlyAuthorization = block.timestamp;
        totalDisbursedOBS += t.amount;
        p.spentOBS += t.amount;
        p.completedTranches += 1;
        t.spent = true;
        t.spentAt = block.timestamp;
        t.recipient = recipient;
        t.proposalId = approvedProposal;
        if (p.completedTranches == p.trancheCount || p.spentOBS == p.totalBudgetOBS) {
            p.completed = true;
            emit ProjectCompleted(projectId);
        }

        // Interaction: OBS vault transfer
        require(obsToken.transfer(recipient, t.amount), "OBS transfer failed");
        emit BimonthlySpendingAuthorized(msg.sender, recipient, t.amount, t.milestone, block.timestamp);
        emit TrancheSpent(projectId, trancheIndex, recipient, t.amount, t.milestone);
    }

    /// @notice Digest used for PQC robot spending authorization (binds project/tranche/recipient/amount/milestone/timing/key).
    function getProjectTrancheAuthDigest(
        uint256 projectId,
        uint256 trancheIndex,
        address recipient,
        uint256 amount,
        string memory projectMilestone
    ) public view returns (bytes32) {
        return keccak256(abi.encode(
            block.chainid,
            address(this),
            roomieBot,
            projectId,
            trancheIndex,
            recipient,
            amount,
            keccak256(bytes(projectMilestone)),
            lastBiMonthlyAuthorization,
            keccak256(roomiePqcPublicKey)
        ));
    }

    /// @notice Compatibility name: requires on-chain PQC proof and matches a registered project tranche.
    /// Prefer authorizeProjectTranche(projectId,trancheIndex,recipient,pqcSignature).
    function authorizeBimonthlySpendingWithPqcProof(
        address recipient,
        uint256 amount,
        string calldata projectMilestone,
        bytes calldata pqcSignature
    ) external onlyRoomieBot {
        (uint256 projectId, uint256 trancheIndex) = _findMatchingNextTranche(recipient, amount, projectMilestone);
        _authorizeProjectTranche(projectId, trancheIndex, recipient, pqcSignature);
    }

    /// @notice Legacy no-proof name kept for ABI but closed (no bypass). Hybrid PQC proof is mandatory.
    function authorizeBimonthlySpending(address, uint256, string calldata) external view onlyRoomieBot {
        revert("PQC proof required: use authorizeProjectTranche or authorizeBimonthlySpendingWithPqcProof");
    }

    function _findMatchingNextTranche(address recipient, uint256 amount, string calldata projectMilestone)
        internal
        view
        returns (uint256 projectId, uint256 trancheIndex)
    {
        bytes32 mHash = keccak256(bytes(projectMilestone));
        for (uint256 pid = 1; pid <= projectCount; pid++) {
            Project storage p = projects[pid];
            if (!p.exists || p.completed) continue;
            uint256 ti = p.completedTranches;
            if (ti >= p.trancheCount) continue;
            Tranche storage t = projectTranches[pid][ti];
            if (t.spent) continue;
            if (t.amount == amount && keccak256(bytes(t.milestone)) == mHash) {
                // recipient is not stored in tranche pre-spend; binding happens in digest
                recipient; // silence unused warning (recipient bound by caller + digest)
                return (pid, ti);
            }
        }
        revert("No matching active tranche");
    }
    /// @notice Backward-compatible digest helper (legacy 3-arg). For new flows use getProjectTrancheAuthDigest.
    function getRobotSpendAuthDigest(address recipient, uint256 amount, string calldata projectMilestone) external view returns (bytes32) {
        // Best-effort: return digest for the matching next tranche if exists, else zero-context digest.
        bytes32 mHash = keccak256(bytes(projectMilestone));
        for (uint256 pid = 1; pid <= projectCount; pid++) {
            Project storage p = projects[pid];
            if (!p.exists || p.completed) continue;
            uint256 ti = p.completedTranches;
            if (ti >= p.trancheCount) continue;
            Tranche storage t = projectTranches[pid][ti];
            if (!t.spent && t.amount == amount && keccak256(bytes(t.milestone)) == mHash) {
                return getProjectTrancheAuthDigest(pid, ti, recipient, amount, projectMilestone);
            }
        }
        return keccak256(abi.encode(block.chainid, address(this), roomieBot, recipient, amount, keccak256(bytes(projectMilestone)), lastBiMonthlyAuthorization, keccak256(roomiePqcPublicKey)));
    }

    function _verifyRobotPqcSignature(bytes32 digest, bytes calldata signature) internal view returns (bool) {
        bytes memory pk = roomiePqcPublicKey;
        if (pk.length == 0 || signature.length == 0) return false;

        // Primary: verify(bytes32,bytes,bytes) -> bool
        (bool ok, bytes memory ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, signature, pk)
        );
        if (ok && ret.length >= 32) {
            if (abi.decode(ret, (bool))) return true;
        }
        // Fallback: verify(bytes32,bytes,bytes32) -> bool (pk hash)
        bytes32 pkHash = keccak256(pk);
        (ok, ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(bytes32,bytes,bytes32)", digest, signature, pkHash)
        );
        if (ok && ret.length >= 32) {
            if (abi.decode(ret, (bool))) return true;
        }
        // Fallback: verify(bytes,bytes,bytes) -> bool
        (ok, ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(bytes,bytes,bytes)", abi.encodePacked(digest), signature, pk)
        );
        if (ok && ret.length >= 32) {
            if (abi.decode(ret, (bool))) return true;
        }
        // Fallback: verify(address,bytes32,bytes,bytes) -> bool
        (ok, ret) = PQC_WOTS_VERIFIER.staticcall(
            abi.encodeWithSignature("verify(address,bytes32,bytes,bytes)", address(this), digest, signature, pk)
        );
        if (ok && ret.length >= 32) {
            if (abi.decode(ret, (bool))) return true;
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

    function getProduceAllocationToIskon() external pure returns (address iskonTemple, uint256 percent) {
        return (ISKON_TEMPLE_ADDRESS, PRODUCE_ALLOCATION_TO_ISKON_PERCENT);
    }

    function isCompliantWithHardcodedRules(string calldata /* description */) external pure returns (bool) {
        // Formal compliance is enforced by Roomie robots off-chain against hardcoded constants above.
        // On-chain: robot's bi-monthly PQC authorization + project/tranche/proposal gates are the final spend gate.
        return true;
    }

    // Compatibility helpers retained from earlier deployment (no fund movement)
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
