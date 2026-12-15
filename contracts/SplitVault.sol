// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import {Initializable} from "@openzeppelin/contracts/proxy/utils/Initializable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/utils/ReentrancyGuard.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/// @notice Append-only membership registration implemented by the ArcSplit factory.
interface IArcSplitFactory {
    function registerMembers(address[] calldata members) external;
}

/// @title SplitVault
/// @notice Non-upgradeable EIP-1167 clone target for pull-based USDC revenue sharing.
/// @dev All monetary values are USDC base units (6 decimals on Arc). Deploy the
/// implementation with Arc USDC: 0x3600000000000000000000000000000000000000.
/// Cumulative floor division leaves less than recipientCount base units of dust
/// per split epoch, without compounding rounding on successive claims. Dust is
/// intentionally retained; multiple settled epochs can accumulate their dust.
/// No receive/fallback is provided: deposits must use ERC-20 USDC, not native gas.
contract SplitVault is Initializable, ReentrancyGuard {
    using SafeERC20 for IERC20;

    uint256 public constant BPS = 10_000;
    uint256 public constant MAX_RECIPIENTS = 20;
    uint256 public constant MAX_FEE_BPS = 100;
    IERC20 public immutable USDC;

    enum LockMode { IMMUTABLE, MULTISIG_MAJORITY, MULTISIG_UNANIMOUS }
    enum ProposalKind { SPLIT_UPDATE, RESCUE }

    struct Proposal {
        ProposalKind kind;
        address proposer;
        uint32 version;
        bool executed;
        bool cancelled;
        uint16 approvals;
        address[] newRecipients;
        uint16[] newShares;
        address token;
        address to;
    }

    address public factory;
    address public creator;
    string public name;
    address public treasury;
    uint256 public waterfallCap;
    LockMode public lockMode;
    uint16 public feeBps;
    address public feeReceiver;
    address[] public recipients;
    mapping(address => uint16) public shares;
    mapping(address => bool) public isRecipient;
    uint256 public totalPaidOut;
    uint256 public waterfallReleased;
    /// @notice Protocol fees whose immediate transfer failed (e.g. blocklisted receiver); withdrawable later.
    uint256 public pendingFees;
    mapping(address => uint256) public claimedGross;
    mapping(address => uint256) public accrued;
    uint256 public distributableAtEpochStart;
    uint32 public splitVersion;
    uint256 public proposalCount;
    mapping(uint256 => Proposal) private _proposals;
    mapping(uint256 => mapping(address => bool)) private _approved;

    error ZeroAddress();
    error InvalidFactory();
    error InvalidRecipientCount();
    error LengthMismatch();
    error DuplicateRecipient(address account);
    error ZeroShare(address account);
    error InvalidShareTotal(uint256 total);
    error FeeTooHigh();
    error NameTooLong();
    error NothingToClaim();
    error NotRecipient();
    error SplitLocked();
    error InvalidRescueToken();
    error InvalidProposal(uint256 id);
    error ProposalNotPending(uint256 id);
    error StaleProposal(uint256 id);
    error AlreadyApproved(uint256 id);
    error NotProposer();
    error InsufficientApprovals(uint256 have, uint256 need);

    event Initialized(address indexed factory, address indexed creator, string name);
    event Claimed(address indexed account, uint256 gross, uint256 net, uint256 fee);
    event FeesWithdrawn(address indexed receiver, uint256 amount);
    event WaterfallReleased(address indexed treasury, uint256 amount);
    event ProposalCreated(uint256 indexed id, ProposalKind kind, address indexed proposer);
    event ProposalApproved(uint256 indexed id, address indexed approver, uint16 approvals);
    event ProposalExecuted(uint256 indexed id);
    event ProposalCancelled(uint256 indexed id);
    event SplitUpdated(uint32 version, address[] recipients, uint16[] shares);
    event ERC20Rescued(address indexed token, address indexed to, uint256 amount);

    modifier onlyRecipient() {
        if (!isRecipient[msg.sender]) revert NotRecipient();
        _;
    }

    /// @notice Sets the token shared by all clones and permanently locks this implementation.
    constructor(IERC20 usdc_) {
        if (address(usdc_) == address(0)) revert ZeroAddress();
        USDC = usdc_;
        _disableInitializers();
    }

    /// @notice Initializes a clone once, snapshots its fee, and registers its members.
    /// @dev Memory parameters keep the wide, fixed frontend ABI stack-efficient.
    function initialize(
        address factory_,
        address creator_,
        string memory name_,
        address[] memory recipients_,
        uint16[] memory shares_,
        address treasury_,
        uint256 waterfallCap_,
        LockMode lockMode_,
        uint16 feeBps_,
        address feeReceiver_
    ) external initializer {
        if (factory_ == address(0) || factory_.code.length == 0 || msg.sender != factory_) {
            revert InvalidFactory();
        }
        if (creator_ == address(0) || feeReceiver_ == address(0)) revert ZeroAddress();
        if (waterfallCap_ > 0 && treasury_ == address(0)) revert ZeroAddress();
        if (bytes(name_).length > 64) revert NameTooLong();
        if (feeBps_ > MAX_FEE_BPS) revert FeeTooHigh();
        _validateSplit(recipients_, shares_);
        factory = factory_;
        creator = creator_;
        name = name_;
        treasury = treasury_;
        waterfallCap = waterfallCap_;
        lockMode = lockMode_;
        feeBps = feeBps_;
        feeReceiver = feeReceiver_;
        _installSplit(recipients_, shares_);
        IArcSplitFactory(factory_).registerMembers(recipients_);
        emit Initialized(factory_, creator_, name_);
    }

    /// @notice Gross USDC received, including amounts already paid out.
    function totalReceived() public view returns (uint256) {
        return USDC.balanceOf(address(this)) + totalPaidOut - pendingFees;
    }

    /// @notice Outstanding, fee-free cost recovery reserved for the treasury.
    function waterfallDue() public view returns (uint256) {
        if (waterfallCap == 0) return 0;
        uint256 received = totalReceived();
        return (received < waterfallCap ? received : waterfallCap) - waterfallReleased;
    }

    /// @notice Cumulative revenue available to members after the one-time cap.
    function distributable() public view returns (uint256) {
        uint256 received = totalReceived();
        return received > waterfallCap ? received - waterfallCap : 0;
    }

    /// @notice Lifetime gross entitlement, including settled previous epochs.
    function entitled(address account) public view returns (uint256) {
        return accrued[account] + (isRecipient[account]
            ? (distributable() - distributableAtEpochStart) * shares[account] / BPS
            : 0);
    }

    /// @notice Unpaid gross entitlement; removed members retain settled claims.
    function claimable(address account) public view returns (uint256) {
        return entitled(account) - claimedGross[account];
    }

    /// @notice Unpaid entitlement after the vault's snapshotted protocol fee.
    function claimableNet(address account) external view returns (uint256) {
        uint256 gross = claimable(account);
        return gross - gross * feeBps / BPS;
    }

    /// @notice Returns parallel arrays for the current split and its claims.
    function getRecipients() external view returns (
        address[] memory accounts,
        uint16[] memory bps,
        uint256[] memory claimedGrossAmounts,
        uint256[] memory claimableAmounts
    ) {
        accounts = recipients;
        uint256 length = accounts.length;
        bps = new uint16[](length);
        claimedGrossAmounts = new uint256[](length);
        claimableAmounts = new uint256[](length);
        for (uint256 i; i < length; ++i) {
            address account = accounts[i];
            bps[i] = shares[account];
            claimedGrossAmounts[i] = claimedGross[account];
            claimableAmounts[i] = claimable(account);
        }
    }

    /// @notice Frontend summary of the vault configuration and lifetime totals.
    function summary() external view returns (
        string memory vaultName,
        address vaultCreator,
        address vaultTreasury,
        uint256 cap,
        uint256 released,
        LockMode mode,
        uint16 feeBasisPoints,
        uint256 received,
        uint256 paidOut,
        uint32 version,
        uint256 recipientCount
    ) {
        vaultName = name;
        vaultCreator = creator;
        vaultTreasury = treasury;
        cap = waterfallCap;
        released = waterfallReleased;
        mode = lockMode;
        feeBasisPoints = feeBps;
        received = totalReceived();
        paidOut = totalPaidOut;
        version = splitVersion;
        recipientCount = recipients.length;
    }

    /// @notice Claims the caller's outstanding entitlement.
    function claim() external nonReentrant {
        _claim(msg.sender);
    }

    /// @notice Anyone may trigger a claim; funds always go to account.
    function claimFor(address account) external nonReentrant {
        _claim(account);
    }

    /// @notice Anyone may release the outstanding treasury cost-recovery allocation.
    function releaseWaterfall() external nonReentrant {
        uint256 amount = waterfallDue();
        if (amount == 0) revert NothingToClaim();
        waterfallReleased += amount;
        totalPaidOut += amount;
        USDC.safeTransfer(treasury, amount);
        emit WaterfallReleased(treasury, amount);
    }

    /// @notice Pushes fees that could not be delivered at claim time to the fee receiver.
    function withdrawFees() external nonReentrant {
        uint256 amount = pendingFees;
        if (amount == 0) revert NothingToClaim();
        pendingFees = 0;
        USDC.safeTransfer(feeReceiver, amount);
        emit FeesWithdrawn(feeReceiver, amount);
    }

    /// @notice Creates a split proposal and records the proposer's first approval.
    function proposeSplit(address[] memory newRecipients, uint16[] memory newShares)
        external onlyRecipient returns (uint256 id)
    {
        if (lockMode == LockMode.IMMUTABLE) revert SplitLocked();
        _validateSplit(newRecipients, newShares);
        id = _createProposal(ProposalKind.SPLIT_UPDATE);
        _proposals[id].newRecipients = newRecipients;
        _proposals[id].newShares = newShares;
    }

    /// @notice Proposes recovery of a non-USDC ERC-20; available in every lock mode.
    function proposeRescue(address token, address to) external onlyRecipient returns (uint256 id) {
        if (token == address(0) || token == address(USDC)) revert InvalidRescueToken();
        if (to == address(0)) revert ZeroAddress();
        id = _createProposal(ProposalKind.RESCUE);
        _proposals[id].token = token;
        _proposals[id].to = to;
    }

    /// @notice Approves a pending proposal from the current split version once.
    function approve(uint256 id) external onlyRecipient {
        Proposal storage proposal = _pendingProposal(id);
        if (_approved[id][msg.sender]) revert AlreadyApproved(id);
        _approved[id][msg.sender] = true;
        ++proposal.approvals;
        emit ProposalApproved(id, msg.sender, proposal.approvals);
    }

    /// @notice Only its proposer may cancel a pending proposal.
    function cancel(uint256 id) external onlyRecipient {
        Proposal storage proposal = _pendingProposal(id);
        if (msg.sender != proposal.proposer) revert NotProposer();
        proposal.cancelled = true;
        emit ProposalCancelled(id);
    }

    /// @notice Executes an approved proposal; even single-member proposals use this path.
    function execute(uint256 id) external nonReentrant {
        Proposal storage proposal = _pendingProposal(id);
        uint256 required = threshold(proposal.kind);
        if (proposal.approvals < required) {
            revert InsufficientApprovals(proposal.approvals, required);
        }
        proposal.executed = true;
        if (proposal.kind == ProposalKind.SPLIT_UPDATE) {
            _executeSplit(proposal);
        } else {
            IERC20 token = IERC20(proposal.token);
            uint256 amount = token.balanceOf(address(this));
            token.safeTransfer(proposal.to, amount);
            emit ERC20Rescued(proposal.token, proposal.to, amount);
        }
        emit ProposalExecuted(id);
    }

    /// @notice Headcount approval threshold; rescue always requires strict majority.
    function threshold(ProposalKind kind) public view returns (uint256) {
        if (kind == ProposalKind.RESCUE) return recipients.length / 2 + 1;
        if (lockMode == LockMode.IMMUTABLE) revert SplitLocked();
        return lockMode == LockMode.MULTISIG_UNANIMOUS ? recipients.length : recipients.length / 2 + 1;
    }

    /// @notice Returns all proposal fields, including replacement-recipient arrays.
    function getProposal(uint256 id) external view returns (Proposal memory) {
        if (id == 0 || id > proposalCount) revert InvalidProposal(id);
        return _proposals[id];
    }

    /// @notice Whether account recorded an approval for this proposal.
    function hasApproved(uint256 id, address account) external view returns (bool) {
        return _approved[id][account];
    }

    function _claim(address account) private {
        uint256 amount = claimable(account);
        if (amount == 0) revert NothingToClaim();
        claimedGross[account] += amount;
        totalPaidOut += amount;
        uint256 fee = amount * feeBps / BPS;
        uint256 net = amount - fee;
        USDC.safeTransfer(account, net);
        // A failing fee transfer must never freeze member claims: park it for withdrawFees().
        if (fee != 0 && !_tryTransfer(feeReceiver, fee)) pendingFees += fee;
        emit Claimed(account, amount, net, fee);
    }

    function _tryTransfer(address to, uint256 amount) private returns (bool) {
        (bool ok, bytes memory ret) = address(USDC).call(abi.encodeCall(IERC20.transfer, (to, amount)));
        return ok && (ret.length == 0 || (ret.length == 32 && abi.decode(ret, (bool))));
    }

    function _validateSplit(address[] memory accounts, uint16[] memory bps) private pure {
        uint256 length = accounts.length;
        if (length == 0 || length > MAX_RECIPIENTS) revert InvalidRecipientCount();
        if (length != bps.length) revert LengthMismatch();
        uint256 total;
        for (uint256 i; i < length; ++i) {
            if (accounts[i] == address(0)) revert ZeroAddress();
            if (bps[i] == 0) revert ZeroShare(accounts[i]);
            for (uint256 j; j < i; ++j) {
                if (accounts[j] == accounts[i]) revert DuplicateRecipient(accounts[i]);
            }
            total += bps[i];
        }
        if (total != BPS) revert InvalidShareTotal(total);
    }

    function _installSplit(address[] memory accounts, uint16[] memory bps) private {
        recipients = accounts;
        for (uint256 i; i < accounts.length; ++i) {
            isRecipient[accounts[i]] = true;
            shares[accounts[i]] = bps[i];
        }
    }

    function _createProposal(ProposalKind kind) private returns (uint256 id) {
        id = ++proposalCount;
        Proposal storage proposal = _proposals[id];
        proposal.kind = kind;
        proposal.proposer = msg.sender;
        proposal.version = splitVersion;
        proposal.approvals = 1;
        _approved[id][msg.sender] = true;
        emit ProposalCreated(id, kind, msg.sender);
        emit ProposalApproved(id, msg.sender, 1);
    }

    function _pendingProposal(uint256 id) private view returns (Proposal storage proposal) {
        if (id == 0 || id > proposalCount) revert InvalidProposal(id);
        proposal = _proposals[id];
        if (proposal.executed || proposal.cancelled) revert ProposalNotPending(id);
        if (proposal.version != splitVersion) revert StaleProposal(id);
    }

    function _executeSplit(Proposal storage proposal) private {
        uint256 currentDistributable = distributable();
        uint256 epochRevenue = currentDistributable - distributableAtEpochStart;
        for (uint256 i; i < recipients.length; ++i) {
            address account = recipients[i];
            accrued[account] += epochRevenue * shares[account] / BPS;
            delete isRecipient[account];
            delete shares[account];
        }
        distributableAtEpochStart = currentDistributable;
        _installSplit(proposal.newRecipients, proposal.newShares);
        ++splitVersion;
        IArcSplitFactory(factory).registerMembers(proposal.newRecipients);
        emit SplitUpdated(splitVersion, proposal.newRecipients, proposal.newShares);
    }
}
