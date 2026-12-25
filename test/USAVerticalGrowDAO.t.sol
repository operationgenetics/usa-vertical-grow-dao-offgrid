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
    function balanceOf(address account) external view returns (uint256) { return balances[account]; }
    function allowance(address owner, address spender) external view returns (uint256) { return allowances[owner][spender]; }
    function approve(address spender, uint256 amount) external returns (bool) { allowances[msg.sender][spender] = amount; return true; }
    function mint(address account, uint256 amount) external { balances[account] += amount; }
}

contract MockOBS is IERC20 {
    mapping(address => uint256) public balances;
    mapping(address => mapping(address => uint256)) public allowances;
    uint256 public totalDaiCollectedValue;
    uint256 public daiReserveValue;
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
    function balanceOf(address account) external view returns (uint256) { return balances[account]; }
    function allowance(address owner, address spender) external view returns (uint256) { return allowances[owner][spender]; }
    function approve(address spender, uint256 amount) external returns (bool) { allowances[msg.sender][spender] = amount; return true; }
    function mint(address account, uint256 amount) external { balances[account] += amount; }
    function setTotalDaiCollected(uint256 v) external { totalDaiCollectedValue = v; }
    function setDaiReserve(uint256 v) external { daiReserveValue = v; }
    function totalDaiCollected() external view returns (uint256) { return totalDaiCollectedValue; }
    function daiReserve() external view returns (uint256) { return daiReserveValue; }
}

// Fallback-only mock (no totalDaiCollected)
contract MockOBSReserveOnly {
    mapping(address => uint256) public balances;
    uint256 public daiReserveValue;
    function balanceOf(address account) external view returns (uint256) { return balances[account]; }
    function transfer(address, uint256) external pure returns (bool) { return true; }
    function transferFrom(address, address, uint256) external pure returns (bool) { return true; }
    function allowance(address, address) external pure returns (uint256) { return 0; }
    function setDaiReserve(uint256 v) external { daiReserveValue = v; }
    function daiReserve() external view returns (uint256) { return daiReserveValue; }
    function mint(address account, uint256 amount) external { balances[account] += amount; }
}

contract MockPQCVerifier {
    bool public result = true;
    function setResult(bool v) external { result = v; }
    function verify(bytes32, bytes calldata, bytes calldata) external view returns (bool) { return result; }
    function verify(bytes32, bytes calldata, bytes32) external view returns (bool) { return result; }
}

contract USAVerticalGrowDAOTest is Test {
    USAVerticalGrowDAO dao;
    MockDAI dai;
    MockOBS obs;

    address user1 = address(0x2);
    address user2 = address(0x3);
    address updateWallet = 0xaF570ce3b32D765b1236635B0f541a7487A1fB8e;
    address roomieBot = address(0x4);
    address recipient = address(0x5);
    address pqcVerifier = 0x5158443984BC23AAEdcc920Ee39e3f2fEA1E4588;

    function setUp() public {
        dai = new MockDAI();
        MockOBS mockImpl = new MockOBS();
        vm.etch(daoObsAddress(), address(mockImpl).code);
        obs = MockOBS(daoObsAddress());
        dao = new USAVerticalGrowDAO();
    }

    function daoObsAddress() internal pure returns (address) {
        return 0x57f77AeD5605Be539C055A56fB267D38d794Ec4A;
    }

    function _setupRobotAndProject() internal returns (uint256 projectId) {
        bytes memory key = hex"beefcafe1234";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, key);

        uint256[] memory amounts = new uint256[](2);
        amounts[0] = 50_000 * 1e18;
        amounts[1] = 40_000 * 1e18;
        string[] memory milestones = new string[](2);
        milestones[0] = "USA vertical grow phase 1 - solar + AWG - food bank distribution";
        milestones[1] = "USA vertical grow phase 2 - battery storage - eco packaging";
        vm.prank(updateWallet);
        projectId = dao.registerProject("USA Off-Grid Grow", 90_000 * 1e18, amounts, milestones);

        // governance approval
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("Fund USA off-grid grow project", 7);
        vm.prank(user1);
        dao.vote(1, true);
        vm.warp(block.timestamp + 8 days);
        dao.executeProposal(1);
        vm.prank(updateWallet);
        dao.linkProjectProposal(projectId, 1);
    }

    function _mockPqcPass(uint256 projectId, uint256 trancheIndex, address to) internal {
        (uint256 amount, string memory milestone,,,,) = _tranche(projectId, trancheIndex);
        bytes32 digest = dao.getProjectTrancheAuthDigest(projectId, trancheIndex, to, amount, milestone);
        vm.mockCall(
            pqcVerifier,
            abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, hex"aabbcc", dao.roomiePqcPublicKey()),
            abi.encode(true)
        );
    }

    function _tranche(uint256 projectId, uint256 trancheIndex) internal view returns (uint256 amount, string memory milestone, bool spent, uint256 spentAt, address to, uint256 proposalId) {
        (amount, milestone, spent, spentAt, to) = dao.getTranche(projectId, trancheIndex);
        proposalId = 0;
    }

    // ── 1. OBS token connectivity + bonding curve 5B DAI (real OBS API) ──
    function test_OBSTokenConnection() public view {
        assertEq(dao.OBS_TOKEN_ADDRESS(), daoObsAddress(), "OBS address mismatch");
        assertEq(address(dao.obsToken()), daoObsAddress(), "obsToken mismatch");
        assertEq(dao.THRESHOLD_DAI(), 5_000_000_000 * 1e18, "threshold mismatch");
        assertEq(dao.PQC_WOTS_VERIFIER(), pqcVerifier, "PQC verifier mismatch");
    }

    function test_BondingCurveUnlockLogic() public {
        assertFalse(dao.checkFundsUnlocked(), "should be locked initially");
        obs.setTotalDaiCollected(4_999_999_999 * 1e18);
        assertFalse(dao.checkFundsUnlocked(), "just under threshold should be locked");
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        assertTrue(dao.checkFundsUnlocked(), "at 5B should be unlocked");
        obs.setTotalDaiCollected(6_000_000_000 * 1e18);
        assertTrue(dao.checkFundsUnlocked(), "above threshold still unlocked");
    }

    function test_BondingCurveFallbackToDaiReserve() public {
        MockOBSReserveOnly impl = new MockOBSReserveOnly();
        vm.etch(daoObsAddress(), address(impl).code);
        MockOBSReserveOnly obs2 = MockOBSReserveOnly(daoObsAddress());
        obs2.setDaiReserve(5_000_000_000 * 1e18);
        assertTrue(dao.checkFundsUnlocked(), "fallback daiReserve should unlock");
    }

    // ── 2. Weighted voting: 100 LP monthly, expire EOM, 50 to propose, 1:1 votes ──
    function test_LPExpirationAndVoting() public {
        vm.startPrank(user1);
        dao.joinDAO();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18, "join should give 100");
        dao.createProposal("Expand vertical grow capacity - USA food banks", 1);
        assertEq(dao.getEffectiveLPBalance(user1), 50 * 1e18, "after proposal 50 remains");
        vm.stopPrank();
        vm.prank(user2);
        dao.joinDAO();
        assertEq(dao.getEffectiveLPBalance(user2), 100 * 1e18, "user2 100");
        vm.prank(user1);
        dao.vote(1, true);
        vm.prank(user2);
        dao.vote(1, false);
        (,, , uint256 forVotes, uint256 againstVotes,,,,) = dao.proposals(1);
        assertEq(forVotes, 50 * 1e18, "forVotes 50");
        assertEq(againstVotes, 100 * 1e18, "againstVotes 100");

        vm.warp(block.timestamp + 35 days);
        assertEq(dao.getEffectiveLPBalance(user1), 0, "expired after 35 days");
        assertEq(dao.getEffectiveLPBalance(user2), 0, "user2 expired");
        vm.prank(user2);
        dao.claimMonthlyLP();
        vm.prank(user2);
        dao.createProposal("New USA grow proposal still active", 10);
        vm.prank(user1);
        vm.expectRevert("No active voting weight or tokens expired");
        dao.vote(2, true);
        vm.prank(user1);
        dao.claimMonthlyLP();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18, "reclaim 100 next month");
        vm.prank(user1);
        dao.vote(2, true);
    }

    function test_ProposalRequires50LP() public {
        vm.prank(user1);
        dao.joinDAO();
        vm.prank(user1);
        dao.createProposal("proposal 1", 2);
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
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18);
        vm.warp(block.timestamp + 31 days);
        assertEq(dao.getEffectiveLPBalance(user1), 0);
        vm.prank(user1);
        dao.claimMonthlyLP();
        assertEq(dao.getEffectiveLPBalance(user1), 100 * 1e18);
        vm.prank(user1);
        vm.expectRevert("Already claimed for this month");
        dao.claimMonthlyLP();
    }

    // ── 2b. Governance event ABI ──
    function test_GovernanceEventSignatures() public pure {
        assertEq(bytes4(keccak256("ProposalCreated(uint256,address,string,uint256,uint256)")), bytes4(0x6c98a8c9), "ProposalCreated topic0 mismatch");
        assertEq(bytes4(keccak256("Voted(uint256,address,bool,uint256)")), bytes4(0x7c2de587), "Voted topic0 mismatch");
        assertEq(bytes4(keccak256("createProposal(string,uint256)")), bytes4(0x35facf78), "createProposal selector mismatch");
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
        assertEq(log.topics[1], bytes32(uint256(1)), "topic1 must be indexed proposalId");
        assertEq(log.topics[2], bytes32(uint256(uint160(user1))), "topic2 must be indexed proposer");
        (string memory description, uint256 deadline, uint256 costPaid) = abi.decode(log.data, (string, uint256, uint256));
        assertEq(description, "layout check");
        assertEq(deadline, block.timestamp + 3 days);
        assertEq(costPaid, 50 * 1e18);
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
        assertEq(log.topics[1], bytes32(uint256(1)), "topic1 must be indexed proposalId");
        assertEq(log.topics[2], bytes32(uint256(uint160(user1))), "topic2 must be indexed voter");
        (bool support, uint256 weight) = abi.decode(log.data, (bool, uint256));
        assertTrue(support);
        assertEq(weight, 50 * 1e18);
    }

    function _findLog(Vm.Log[] memory logs, bytes32 topic0) internal pure returns (Vm.Log memory) {
        for (uint256 i = 0; i < logs.length; i++) {
            if (logs[i].topics.length > 0 && logs[i].topics[0] == topic0) return logs[i];
        }
        revert("event log not found");
    }
    // ── 3. Hybrid PQC security + designated wallet + biometric MCU model ──
    function test_DesignatedWalletAndPQC() public view {
        assertEq(dao.DESIGNATED_UPDATE_WALLET(), updateWallet);
        assertEq(dao.ROBOT_ADMIN(), updateWallet);
        assertEq(dao.updateWallet(), updateWallet);
        assertEq(dao.pqcAlgorithmSuite(), "Hybrid Falcon-512 / Dilithium3 + ECDSA secp256k1 with Biometric Template Binding");
    }

    function test_SetupRoomieImmediatelyAfterDeploy() public {
        assertFalse(dao.checkFundsUnlocked(), "should be locked pre-setup");
        bytes memory pqcKey = hex"beefcafe1234";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, pqcKey);
        assertEq(dao.roomieBot(), roomieBot);
        assertEq(dao.roomiePqcPublicKey(), pqcKey);
        assertTrue(dao.isRoomieLinked());
        // update when hardware arrives
        bytes memory newKey = hex"deadbeefcafe123456";
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(address(0x6), newKey);
        assertEq(dao.roomieBot(), address(0x6));
        assertEq(dao.roomiePqcPublicKey(), newKey);
        bytes memory newerKey = hex"11223344";
        vm.prank(updateWallet);
        dao.updateRoomiePqcKey(newerKey);
        assertEq(dao.roomiePqcPublicKey(), newerKey);
        // alias
        vm.prank(updateWallet);
        dao.updateDaoPqcPublicKey(hex"5566");
        assertEq(dao.roomiePqcPublicKey(), hex"5566");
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
        vm.prank(updateWallet);
        vm.expectRevert("Unauthorized: Only designated update wallet");
        dao.setupRoomieRobotAndLock(roomieBot, hex"0000");
    }

    // ── 4. Vault receives/holds OBS; no fake DAI deposit unlock ──
    function test_VaultCapabilities() public {
        obs.mint(user1, 500_000 * 1e18);
        vm.prank(user1);
        MockOBS(address(obs)).approve(address(dao), 500_000 * 1e18);
        vm.prank(user1);
        dao.depositOBS(100_000 * 1e18);
        assertEq(dao.getVaultOBSBalance(), 100_000 * 1e18);
        obs.mint(address(dao), 200_000 * 1e18);
        assertEq(dao.getVaultOBSBalance(), 300_000 * 1e18);
        // no depositDAI function (no fake unlock path)
    }

    // ── 5. Robot/PQC 60-day tranche authorization, budget/completion enforced ──
    function test_RobotBimonthlyThrottleAndAntiDump() public {
        uint256 projectId = _setupRobotAndProject();
        // unlock via OBS bonding curve API
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 1_000_000 * 1e18);

        // First tranche (50k) - needs PQC proof
        _mockPqcPass(projectId, 0, recipient);
        vm.prank(roomieBot);
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aabbcc");
        assertEq(dao.getVaultOBSBalance(), 950_000 * 1e18);
        assertEq(dao.totalDisbursedOBS(), 50_000 * 1e18);

        // Second tranche immediately should fail (60 day throttle)
        _mockPqcPass(projectId, 1, recipient);
        vm.prank(roomieBot);
        vm.expectRevert("Bi-monthly throttle: wait 60 days");
        dao.authorizeProjectTranche(projectId, 1, recipient, hex"aabbcc");

        // After 60 days succeeds
        vm.warp(block.timestamp + 60 days + 1);
        _mockPqcPass(projectId, 1, recipient);
        vm.prank(roomieBot);
        dao.authorizeProjectTranche(projectId, 1, recipient, hex"aabbcc");
        assertEq(obs.balanceOf(recipient), 90_000 * 1e18);

        // project completed
        (,,,,, bool completed,) = dao.getProject(projectId);
        assertTrue(completed);
    }

    function test_NoSpendWithoutPQCProof() public {
        uint256 projectId = _setupRobotAndProject();
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 1_000_000 * 1e18);
        // legacy no-proof path reverts
        vm.prank(roomieBot);
        vm.expectRevert("PQC proof required: use authorizeProjectTranche or authorizeBimonthlySpendingWithPqcProof");
        dao.authorizeBimonthlySpending(recipient, 10_000 * 1e18, "x");
        // bad proof fails
        vm.mockCall(pqcVerifier, abi.encodeWithSignature("verify(bytes32,bytes,bytes)", dao.getProjectTrancheAuthDigest(projectId,0,recipient,50_000*1e18,"USA vertical grow phase 1 - solar + AWG - food bank distribution"), hex"baadaabbccdd", dao.roomiePqcPublicKey()), abi.encode(false));
        vm.prank(roomieBot);
        vm.expectRevert("Invalid PQC proof");
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"baadaabbccdd");
    }

    function test_RobotSpendingLockedBeforeBondingCurve() public {
        uint256 projectId = _setupRobotAndProject();
        obs.mint(address(dao), 1_000_000 * 1e18);
        assertFalse(dao.checkFundsUnlocked());
        _mockPqcPass(projectId, 0, recipient);
        vm.prank(roomieBot);
        vm.expectRevert("Treasury locked: 5B DAI bonding curve threshold not met");
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aabbcc");
        // unlock via real OBS curve API then works
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        _mockPqcPass(projectId, 0, recipient);
        vm.prank(roomieBot);
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aabbcc");
        assertEq(obs.balanceOf(recipient), 50_000 * 1e18);
    }

    function test_OnlyRoomieCanSpend() public {
        uint256 projectId = _setupRobotAndProject();
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 100_000 * 1e18);
        _mockPqcPass(projectId, 0, recipient);
        vm.prank(user1);
        vm.expectRevert("Unauthorized: Only Roomie robot");
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aabbcc");
    }

    function test_CannotSpendBeyondBudgetOrWhenCompleted() public {
        // register project where tranche sum equals budget and ensure no extra spend possible
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"beef");
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 10_000 * 1e18;
        string[] memory milestones = new string[](1);
        milestones[0] = "only tranche";
        vm.prank(updateWallet);
        uint256 projectId = dao.registerProject("Small", 10_000 * 1e18, amounts, milestones);
        vm.prank(user1); dao.joinDAO();
        vm.prank(user1); dao.createProposal("p", 7);
        vm.prank(user1); dao.vote(1, true);
        vm.warp(block.timestamp + 8 days);
        dao.executeProposal(1);
        vm.prank(updateWallet); dao.linkProjectProposal(projectId, 1);
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 100_000 * 1e18);
        bytes32 digest = dao.getProjectTrancheAuthDigest(projectId, 0, recipient, 10_000 * 1e18, "only tranche");
        vm.mockCall(pqcVerifier, abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, hex"aa", hex"beef"), abi.encode(true));
        vm.prank(roomieBot);
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aa");
        // project completed, cannot spend again
        vm.warp(block.timestamp + 61 days);
        vm.prank(roomieBot);
        vm.expectRevert("Project already completed");
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aa");
    }

    function test_RequiresApprovedProposalLink() public {
        vm.prank(updateWallet);
        dao.setupRoomieRobotAndLock(roomieBot, hex"beef");
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = 10_000 * 1e18;
        string[] memory milestones = new string[](1);
        milestones[0] = "m1";
        vm.prank(updateWallet);
        uint256 projectId = dao.registerProject("P", 10_000 * 1e18, amounts, milestones);
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 100_000 * 1e18);
        bytes32 digest = dao.getProjectTrancheAuthDigest(projectId, 0, recipient, 10_000 * 1e18, "m1");
        vm.mockCall(pqcVerifier, abi.encodeWithSignature("verify(bytes32,bytes,bytes)", digest, hex"aa", hex"beef"), abi.encode(true));
        vm.prank(roomieBot);
        vm.expectRevert("Project has no approved proposal");
        dao.authorizeProjectTranche(projectId, 0, recipient, hex"aa");
    }

    function test_CompatAuthorizeBimonthlySpendingWithPqcProof() public {
        uint256 projectId = _setupRobotAndProject();
        obs.setTotalDaiCollected(5_000_000_000 * 1e18);
        obs.mint(address(dao), 1_000_000 * 1e18);
        _mockPqcPass(projectId, 0, recipient);
        vm.prank(roomieBot);
        dao.authorizeBimonthlySpendingWithPqcProof(recipient, 50_000 * 1e18, "USA vertical grow phase 1 - solar + AWG - food bank distribution", hex"aabbcc");
        assertEq(obs.balanceOf(recipient), 50_000 * 1e18);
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
    }

    function test_ProduceAllocation() public view {
        (address iskon, uint256 pct) = dao.getProduceAllocationToIskon();
        assertEq(iskon, 0x065daAC1da822B884B2B96BBD92b6C8e23A0Db3e);
        assertEq(pct, 50);
    }
}
