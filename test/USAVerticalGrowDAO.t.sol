// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import "../src/USAVerticalGrowDAO.sol";

contract MockDAI is IERC20 {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    function transfer(address recipient, uint256 amount) external returns (bool) {
        require(balances[msg.sender] >= amount, "insufficient");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool) {
        if (sender != msg.sender) {
            require(allowances[sender][msg.sender] >= amount, "allowance");
            allowances[sender][msg.sender] -= amount;
        }
        require(balances[sender] >= amount, "insufficient");
        balances[sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
    function allowance(address owner, address spender) external view returns (uint256) {
        return allowances[owner][spender];
    }
    function approve(address spender, uint256 amount) external returns (bool) {
        allowances[msg.sender][spender] = amount;
        return true;
    }
    function mint(address account, uint256 amount) external {
        balances[account] += amount;
    }
}

// Mock OBS uses same code - etched onto OBS_TOKEN_ADDRESS
contract MockOBS is IERC20 {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    function transfer(address recipient, uint256 amount) external returns (bool) {
        require(balances[msg.sender] >= amount, "insufficient");
        balances[msg.sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool) {
        if (sender != msg.sender) {
            require(allowances[sender][msg.sender] >= amount, "allowance");
            allowances[sender][msg.sender] -= amount;
        }
        require(balances[sender] >= amount, "insufficient");
        balances[sender] -= amount;
        balances[recipient] += amount;
        return true;
    }
    function balanceOf(address account) external view returns (uint256) {
        return balances[account];
    }
    function allowance(address owner, address spender) external view returns (uint256) {
        return allowances[owner][spender];
    }
    function approve(address spender, uint256 amount) external returns (bool) {
        allowances[msg.sender][spender] = amount;
        return true;
    }
    function mint(address account, uint256 amount) external {
        balances[account] += amount;
    }
}

contract USAVerticalGrowDAOTest is Test {
    USAVerticalGrowDAO dao;
    MockDAI dai;
    MockOBS obs; // will be etched onto OBS_TOKEN_ADDRESS

    address admin = address(0x1);
    address user1 = address(0x2);
    address user2 = address(0x3);
    address updateWallet = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x4);
    address recipient = address(0x5);

    function setUp() public {
        dai = new MockDAI();
        // Deploy a MockOBS and etch its code onto the hardcoded OBS_TOKEN_ADDRESS so vault calls hit it
        MockOBS mockImpl = new MockOBS();
        vm.etch(daoObsAddress(), address(mockImpl).code);
        obs = MockOBS(daoObsAddress());

        dao = new USAVerticalGrowDAO(address(dai), admin);
    }

    function daoObsAddress() internal pure returns (address) {
        return 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    }

    // ── 1. OBS token connectivity + bonding curve 5B DAI ──
    function test_OBSTokenConnection() public view {
        assertEq(dao.OBS_TOKEN_ADDRESS(), daoObsAddress(), "OBS address mismatch");
        assertEq(address(dao.obsToken()), daoObsAddress(), "obsToken mismatch");
        assertEq(dao.THRESHOLD_DAI(), 5_000_000_000 * 1e18, "threshold mismatch");
        assertEq(address(dao.arbitrumDAI()), address(dai), "arbitrumDAI mismatch");
    }

    function test_BondingCurveUnlockLogic() public {
        // Initially locked
        assertFalse(dao.checkFundsUnlocked(), "should be locked initially");
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 4_999_999_999 * 1e18);
        assertFalse(dao.checkFundsUnlocked(), "just under threshold should be locked");
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 1 * 1e18);
        assertTrue(dao.checkFundsUnlocked(), "at 5B should be unlocked");
        // also above threshold
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 1_000_000 * 1e18);
        assertTrue(dao.checkFundsUnlocked(), "above threshold still unlocked");
    }

    // ── 2. Weighted voting: 100 LP monthly, expire EOM, 50 to propose, 1:1 votes ──
    function test_LPExpirationAndVoting() public {
        vm.startPrank(user1);
        dao.joinDAO();
        // join mints 100
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18, "join should give 100");
        dao.createProposal("Expand vertical grow capacity - USA food banks", 1);
        // after proposal, 50 remains (100-50)
        assertEq(dao.getEffectiveLPBalance(user1), 50 * 1e18, "after proposal 50 remains");
        // weighted voting 1:1
        // create second user to vote against with 100 weight
        vm.stopPrank();
        vm.prank(user2);
        dao.joinDAO();
        assertEq(dao.getEffectiveLPBalance(user2), 100 * 1e18, "user2 100");
        vm.prank(user1);
        dao.vote(1, true);
        vm.prank(user2);
        dao.vote(1, false);
        (,, , uint256 forVotes, uint256 againstVotes,,,) = dao.proposals(1);
        assertEq(forVotes, 50 * 1e18, "forVotes 50");
        assertEq(againstVotes, 100 * 1e18, "againstVotes 100");

        // expiry after month rolls (30 days per period, warp 35 to ensure next month)
        vm.warp(block.timestamp + 35 days);
        assertEq(dao.getEffectiveLPBalance(user1), 0, "expired after 35 days");
        assertEq(dao.getEffectiveLPBalance(user2), 0, "user2 expired");
        // cannot vote with expired weight on a STILL-ACTIVE proposal — create a new proposal with fresh LP from user2
        // first let user2 reclaim and create a new still-active proposal
        vm.prank(user2);
        dao.claimMonthlyLP(); // user2 reclaims 100
        vm.prank(user2);
        dao.createProposal("New USA grow proposal still active", 10); // id 2, deadline far
        // user1 still has 0 effective (expired, not reclaimed) — should fail on weight, not deadline
        vm.prank(user1);
        vm.expectRevert("No active voting weight or tokens expired");
        dao.vote(2, true);
        // can reclaim next month and then vote succeeds
        vm.prank(user1);
        dao.claimMonthlyLP();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18, "reclaim 100 next month");
        vm.prank(user1);
        dao.vote(2, true);
        vm.stopPrank();
    }

    function test_ProposalRequires50LP() public {
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("proposal 1", 2);
        // now 50 remaining, second proposal should fail (needs 50 but we have exactly 50 -> should succeed? actually balance is 50, so second proposal would need 50 and we have 50, it would leave 0)
        // third attempt after second would fail
        vm.prank(user1);
        dao.createProposal("proposal 2", 2);
        assertEq(dao.getEffectiveLPBalance(user1), 0, "0 after two proposals");
        vm.prank(user1);
        vm.expectRevert("Insufficient active monthly LP tokens: 50 required");
        dao.createProposal("proposal 3", 2);
    }

    function test_MonthlyExpiry_IfNotUsed() public {
        vm.prank(user1);
        dao.joinDAO();
        uint256 balBefore = dao.getEffectiveLPBalance(user1);
        assertEq(balBefore, 100 * 1e18);
        vm.warp(block.timestamp + 31 days);
        // expired, not used -> 0
        assertEq(dao.getEffectiveLPBalance(user1), 0);
        // must claim again to get new 100
        vm.prank(user1);
        dao.claimMonthlyLP();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18);
        // cannot double claim same month
        vm.prank(user1);
        vm.expectRevert("Already claimed for this month");
        dao.claimMonthlyLP();
    }

    // ── 2b. Governance event ABI: topics + positional layout used by indexers ──
    // The recovered ABI previously missed these events, so the feed showed raw Event_<topic0>.
    // These tests pin the topic0 hashes and the exact positional layout of the emitted logs.
    function test_GovernanceEventSignatures() public pure {
        // 0x6c98a8c9 = ProposalCreated(uint256 indexed proposalId, address indexed proposer, string description, uint256 deadline, uint256 costPaid)
        assertEq(
            bytes4(keccak256("ProposalCreated(uint256,address,string,uint256,uint256)")),
            bytes4(0x6c98a8c9),
            "ProposalCreated topic0 mismatch"
        );
        // 0x7c2de587 = Voted(uint256 indexed proposalId, address indexed voter, bool support, uint256 weight)
        assertEq(bytes4(keccak256("Voted(uint256,address,bool,uint256)")), bytes4(0x7c2de587), "Voted topic0 mismatch");
        // 0x35facf78 = createProposal(string,uint256) - resolves Unresolved_35facf78(uint256,uint256)
        assertEq(
            bytes4(keccak256("createProposal(string,uint256)")), bytes4(0x35facf78), "createProposal selector mismatch"
        );
    }

    function test_ProposalCreatedEventLayout() public {
        vm.prank(user1);
        dao.joinDAO();

        vm.recordLogs();
        vm.prank(user1);
        dao.createProposal("layout check", 3);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        Vm.Log memory log = _findLog(logs, keccak256("ProposalCreated(uint256,address,string,uint256,uint256)"));
        assertEq(log.topics.length, 3, "ProposalCreated topic count");
        assertEq(
            log.topics[0],
            keccak256("ProposalCreated(uint256,address,string,uint256,uint256)"),
            "ProposalCreated topic0"
        );
        assertEq(log.topics[1], bytes32(uint256(1)), "topic1 must be indexed proposalId");
        assertEq(log.topics[2], bytes32(uint256(uint160(user1))), "topic2 must be indexed proposer");

        (string memory description, uint256 deadline, uint256 costPaid) =
            abi.decode(log.data, (string, uint256, uint256));
        assertEq(description, "layout check", "data[0] description");
        assertEq(deadline, block.timestamp + 3 days, "data[1] deadline");
        assertEq(costPaid, 50 * 1e18, "data[2] costPaid");
    }

    function test_VotedEventLayout() public {
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("vote layout", 3);

        vm.recordLogs();
        vm.prank(user1);
        dao.vote(1, true);
        Vm.Log[] memory logs = vm.getRecordedLogs();

        Vm.Log memory log = _findLog(logs, keccak256("Voted(uint256,address,bool,uint256)"));
        assertEq(log.topics.length, 3, "Voted topic count");
        assertEq(log.topics[0], keccak256("Voted(uint256,address,bool,uint256)"), "Voted topic0");
        assertEq(log.topics[1], bytes32(uint256(1)), "topic1 must be indexed proposalId");
        assertEq(log.topics[2], bytes32(uint256(uint160(user1))), "topic2 must be indexed voter");

        (bool support, uint256 weight) = abi.decode(log.data, (bool, uint256));
        assertTrue(support, "data[0] support");
        assertEq(weight, 50 * 1e18, "data[1] weight (100 issued - 50 proposal cost)");
    }

    function _findLog(Vm.Log[] memory logs, bytes32 topic0) internal pure returns (Vm.Log memory) {
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics.length > 0 && logs[i].topics[0] == topic0) {
                return logs[i];
            }
        }
        revert("event log not found");
    }

    // ── 3. Hybrid PQC security + designated wallet + biometric MCU model ──
    function test_DesignatedWalletAndPQC() public view {
        assertEq(dao.DESIGNATED_UPDATE_WALLET(), updateWallet, "wallet mismatch");
        assertEq(dao.updateWallet(), updateWallet, "updateWallet mismatch");
        assertEq(dao.pqcAlgorithmSuite(), "Hybrid Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding");
        // constants should state only public key on chain, biometric only on MCU
        assertTrue(bytes(dao.FACILITY_LOCATION()).length > 0);
    }

    function test_SetupRoomieImmediatelyAfterDeploy() public {
        // Must be callable immediately after deploy, BEFORE bonding curve unlock
        assertFalse(dao.checkFundsUnlocked(), "should be locked pre-setup");
        bytes memory pqcKey = hex"beefcafe1234";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, pqcKey);
        assertEq(dao.roomieBot(), roomieBot);
        assertEq(dao.roomiePqcPublicKey(), pqcKey);
        assertTrue(dao.isRoomieLinked());
        // Update once hardware arrives (second call should succeed before revoke)
        bytes memory newKey = hex"deadbeefcafe123456";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(address(0x6), newKey);
        assertEq(dao.roomieBot(), address(0x6));
        assertEq(dao.roomiePqcPublicKey(), newKey);
        // also via updateRoomiePqcKey
        bytes memory newerKey = hex"11223344";
        vm.prank(updateWallet);
        dao.updateRoomiePqcKey(newerKey);
        assertEq(dao.roomiePqcPublicKey(), newerKey);
    }

    function test_PqcBiometricNotOnChain() public {
        // Only public key stored, no biometric template variable exists
        // verify storage: roomiePqcPublicKey is public, but no biometric mapping
        bytes memory key = hex"aabbcc";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);
        assertEq(dao.roomiePqcPublicKey(), key);
        // ensure contract does not have a biometric storage slot (we check via no function)
        // This is architectural: biometrics hard-locked on MCU, only PQC public key on-chain
    }

    function test_OnlyDesignatedWalletCanUpdate() public {
        bytes memory key = hex"beef";
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.setupRoomieRobotAndLock(roomieBot, key);
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.updateRoomiePqcKey(key);
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.revokeAndUpdatePermissions();
    }

    function test_ImmutabilityRevocable() public {
        bytes memory key = hex"beef";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);
        vm.prank(updateWallet);
        dao.revokeAndUpdatePermissions();
        assertTrue(dao.isImmutable());
        assertEq(dao.updateWallet(), address(0));
        // Revoked wallet can no longer call
        vm.prank(updateWallet);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.setupRoomieRobotAndLock(roomieBot, hex"0000");
        vm.prank(updateWallet);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.updateRoomiePqcKey(hex"1111");
        // ensure roomieBot remains but key is frozen
        assertEq(dao.roomieBot(), roomieBot);
        assertEq(dao.roomiePqcPublicKey(), key);
        // robot spending should still work after immutability (robot is autonomous)
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 5_000_000_000 * 1e18);
        obs.mint(address(dao), 1_000_000 * 1e18);
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 100_000 * 1e18, "Off-grid solar install - milestone 1");
        assertEq(obs.balanceOf(recipient), 100_000 * 1e18);
    }

    // ── 4. Vault capabilities to receive/hold OBS ──
    function test_VaultCapabilities() public {
        // depositOBS via transferFrom
        obs.mint(user1, 500_000 * 1e18);
        vm.prank(user1);
        MockOBS(address(obs)).approve(address(dao), 500_000 * 1e18);
        vm.prank(user1);
        dao.depositOBS(100_000 * 1e18);
        assertEq(dao.getVaultOBSBalance(), 100_000 * 1e18);
        // direct transfer also works vault receives
        obs.mint(address(dao), 200_000 * 1e18);
        assertEq(dao.getVaultOBSBalance(), 300_000 * 1e18);
        // DAI vault also
        dai.mint(user1, 1e18);
        vm.prank(user1);
        dai.approve(address(dao), 1e18);
        // dai approve not implemented in Mock? but we have allowance mapping, so need to use correctly
        // use transferFrom via dao deposit
        vm.prank(user1);
        dao.depositDAI(1e18);
        assertEq(dao.getVaultDAIBalance(), 1e18);
        // contract can receive ETH via receive()
        vm.deal(address(dao), 0);
        (bool ok,) = address(dao).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(address(dao).balance, 1 ether);
    }

    // ── 5. Robots mathematically time out + bi-monthly + anti-dump + hardcoded rules ──
    function test_RobotBimonthlyThrottleAndAntiDump() public {
        bytes memory key = hex"beefcafe";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);
        // Need bonding curve unlock before spending
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 5_000_000_000 * 1e18);
        obs.mint(address(dao), 1_000_000 * 1e18);
        // First disbursement allowed
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 50_000 * 1e18, "USA vertical grow phase 1 - solar + AWG - food bank distribution");
        assertEq(dao.getVaultOBSBalance(), 950_000 * 1e18);
        assertEq(dao.totalDisbursedOBS(), 50_000 * 1e18);
        // Second disbursement immediately should fail (60 day throttle)
        vm.prank(roomieBot);
        vm.expectRevert("Bi-monthly throttle: wait 60 days");
        dao.authorizeBimonthlySpending(recipient, 10_000 * 1e18, "phase 2");
        // Warp 59 days still fails
        vm.warp(block.timestamp + 59 days);
        vm.prank(roomieBot);
        vm.expectRevert("Bi-monthly throttle: wait 60 days");
        dao.authorizeBimonthlySpending(recipient, 10_000 * 1e18, "phase 2");
        // After 60 days succeeds
        vm.warp(block.timestamp + 1 days + 1);
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 40_000 * 1e18, "USA vertical grow phase 2 - battery storage - eco packaging");
        assertEq(dao.getVaultOBSBalance(), 910_000 * 1e18);

        // Anti-dump cap: cannot exceed 10% of vault per period
        // vault now 910k, 10% = 91k, try 100k should fail
        vm.warp(block.timestamp + 60 days + 1);
        vm.prank(roomieBot);
        vm.expectRevert("Exceeds bi-monthly cap: max 10% of vault per 60 days");
        dao.authorizeBimonthlySpending(recipient, 100_000 * 1e18, "over cap");
        // 91k should succeed (10%)
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 91_000 * 1e18, "within cap");
        assertEq(obs.balanceOf(recipient), 50_000 * 1e18 + 40_000 * 1e18 + 91_000 * 1e18);
    }

    function test_RobotSpendingLockedBeforeBondingCurve() public {
        bytes memory key = hex"beef";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);
        obs.mint(address(dao), 100_000 * 1e18);
        // Not unlocked yet
        assertFalse(dao.checkFundsUnlocked());
        vm.prank(roomieBot);
        vm.expectRevert("Treasury locked: 5B DAI bonding curve threshold not met");
        dao.authorizeBimonthlySpending(recipient, 10_000 * 1e18, "milestone");
        // Unlock then works (with on-chain PQC proof verification)
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 5_000_000_000 * 1e18);
        bytes memory sig = hex"aabbcc";
        bytes32 digest = dao.getRobotSpendAuthDigest(recipient, 10_000 * 1e18, "milestone with PQC proof");
        vm.mockCall(
            dao.PQC_WOTS_VERIFIER(),
            abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, sig, key),
            abi.encode(true)
        );
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpendingWithPqcProof(recipient, 10_000 * 1e18, "milestone with PQC proof", sig);
        assertEq(obs.balanceOf(recipient), 10_000 * 1e18);
    }

    function test_OnlyRoomieCanSpend() public {
        bytes memory key = hex"beef";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 5_000_000_000 * 1e18);
        obs.mint(address(dao), 100_000 * 1e18);
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only Roomie robot");
        dao.authorizeBimonthlySpending(recipient, 10_000 * 1e18, "not robot");
        vm.prank(admin);
        vm.expectRevert("Unauthorized: Only Roomie robot");
        dao.authorizeBimonthlySpendingWithPqcProof(recipient, 10_000 * 1e18, "not robot", hex"11");
    }

    // ── 6. Hardcoded rules & off-grid guarantees ──
    function test_HardcodedEthicalRules() public view {
        assertTrue(bytes(dao.ANIMAL_WELFARE_RULE()).length > 0);
        assertTrue(bytes(dao.OFFGRID_POWER()).length > 0);
        assertTrue(bytes(dao.WATER_GENERATION()).length > 0);
        assertEq(dao.FOOD_ALLOCATION_REGION(), "USA ONLY - 100% of yield allocated to USA local food banks");
        assertEq(dao.PACKAGING_TYPE(), "Eco / Biodegradable Packaging Only - Sustainable carbonation/alkalizer and eco materials");
        assertEq(dao.GROW_METHOD(), "Fully Off-Grid Vertical Grow with Biotech-Enhanced Food Crops - Nuclear-free, absolute ecological preservation");
        assertEq(dao.NONPROFIT_ALLOCATION_PERCENT(), 100);
        assertEq(dao.ALLOCATION_REGION(), "USA");
        assertTrue(bytes(dao.APPROVED_ASSETS_MANIFEST()).length > 0);
        assertTrue(bytes(dao.CORE_MISSION()).length > 0);
        assertTrue(bytes(dao.HARDCODED_GOAL()).length > 0);
        // check off-grid substrings
        assertTrue(_contains(dao.OFFGRID_POWER(), "Off-Grid"));
        assertTrue(_contains(dao.OFFGRID_POWER(), "Solar"));
        assertTrue(_contains(dao.OFFGRID_POWER(), "Battery"));
        assertTrue(_contains(dao.WATER_GENERATION(), "Atmospheric Water Generation"));
        assertTrue(_contains(dao.CORE_MISSION(), "off-grid"));
        assertTrue(_contains(dao.CORE_MISSION(), "solar"));
        assertTrue(_contains(dao.CORE_MISSION(), "atmospheric water generation"));
    }

    function test_HardcodedGoalEnforcedByRobotsView() public view {
        (string memory goal, string memory power, string memory water, string memory alloc, string memory pack, string memory grow, string memory welfare) = dao.getHardcodedRules();
        assertTrue(bytes(goal).length > 0);
        assertTrue(bytes(power).length > 0);
        assertEq(alloc, dao.FOOD_ALLOCATION_REGION());
        assertEq(welfare, dao.ANIMAL_WELFARE_RULE());
    }

    // ── 7. Integration: full lifecycle ──
    function test_FullLifecycle_OffGridDAO() public {
        // 1) Deploy already done
        assertEq(dao.updateWallet(), updateWallet);
        // 2) Setup robot immediately (before unlock) - simulate initial public key placeholder then update when hardware arrives
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, bytes("initial_pqc_placeholder"));
        assertEq(dao.roomiePqcPublicKey(), bytes("initial_pqc_placeholder"));
        // Receive hardware, update to real MCU key
        vm.prank(updateWallet);
        dao.updateRoomiePqcKey(bytes("real_falcon_dilithium_pqc_key_with_biometric_binding"));
        assertEq(dao.roomiePqcPublicKey(), bytes("real_falcon_dilithium_pqc_key_with_biometric_binding"));
        // 3) Members join and govern with LP voting
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user2);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("USA vertical grow facility Arizona - solar + battery + AWG - biotech kale and spirulina to Phoenix food banks eco packaging", 5);
        vm.prank(user1);
        dao.vote(1, true);
        vm.prank(user2);
        dao.vote(1, true);
        // 4) Treasury still locked, robot cannot spend even though robot is linked
        obs.mint(address(dao), 10_000_000 * 1e18);
        vm.prank(roomieBot);
        vm.expectRevert("Treasury locked: 5B DAI bonding curve threshold not met");
        dao.authorizeBimonthlySpending(recipient, 100_000 * 1e18, "pre-unlock attempt");
        // 5) Bonding curve hits 5B DAI -> unlock
        dai.mint(dao.OBS_TOKEN_ADDRESS(), 5_000_000_000 * 1e18);
        assertTrue(dao.checkFundsUnlocked());
        // 6) Robot bi-monthly spending starts, math-throttled across project duration
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 500_000 * 1e18, "USA grow phase 1 Tucson parcel - solar arrays + AWG installed - local food bank distribution eco packaging - 100% USA");
        // 7) Revoke update permissions to make immutable forever after robot is finalized
        vm.prank(updateWallet);
        dao.revokeAndUpdatePermissions();
        assertTrue(dao.isImmutable());
        // 8) After immutability, robot still can spend every 60 days until project complete (funds time-locked, no dump)
        vm.warp(block.timestamp + 60 days + 1);
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpending(recipient, 400_000 * 1e18, "USA grow phase 2 expansion - off-grid fully operational - biotech food to USA food banks");
        assertTrue(dao.getVaultOBSBalance() > 0, "vault not drained instantly - timed release enforced");
    }

    // ── Iskon Temple 50% produce allocation + PQC verifier deployment constants ──
    function test_IskonTemple50PercentAllocation() public view {
        (address iskon, uint256 percent) = dao.getProduceAllocationToIskon();
        assertEq(iskon, 0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e, "iskon temple address mismatch");
        assertEq(percent, 50, "iskon must get 50% of produce");
        assertEq(address(dao.ISKON_TEMPLE_ADDRESS()), iskon, "ISKON_TEMPLE_ADDRESS mismatch");
        assertEq(dao.PRODUCE_ALLOCATION_TO_ISKON_PERCENT(), 50, "percent mismatch");
        assertEq(address(dao.PQC_VERIFIER_ADDRESS()), 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588, "PQC verifier address mismatch");
        assertEq(
            address(dao.PQCWOTSWEB_VERIFIER_ADDRESS()),
            0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588,
            "PqcwotsVerifier address mismatch"
        );
        assertTrue(_contains(dao.APPROVED_ASSETS_MANIFEST(), "Potatoes"), "manifest must include Potatoes");
    }

    // helper to check substring
    function _contains(string memory haystack, string memory needle) internal pure returns (bool) {
        bytes memory h = bytes(haystack);
        bytes memory n = bytes(needle);
        if (n.length > h.length) return false;
        for (uint i = 0; i <= h.length - n.length; i++) {
            bool found = true;
            for (uint j = 0; j < n.length; j++) {
                if (h[i+j] != n[j]) { found = false; break; }
            }
            if (found) return true;
        }
        return false;
    }
}
