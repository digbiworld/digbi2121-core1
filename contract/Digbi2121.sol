// SPDX-License-Identifier: MIT
pragma solidity 0.8.20;

import {ERC721A} from "ERC721A/ERC721A.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {ReentrancyGuard} from "@openzeppelin/contracts/security/ReentrancyGuard.sol";
import {Pausable} from "@openzeppelin/contracts/security/Pausable.sol";
import {ERC2981} from "@openzeppelin/contracts/token/common/ERC2981.sol";
import {Address} from "@openzeppelin/contracts/utils/Address.sol";
import {SafeERC20, IERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/// @title DIGBI 2121 — Sealed Blind Mint ERC721A NFT Collection
/// @notice Blind mint NFT collection with reveal mechanism, on-chain royalties (ERC2981), and admin controls
contract Digbi2121 is ERC721A, ERC2981, Ownable, Pausable, ReentrancyGuard {
    using Address for address payable;
    using SafeERC20 for IERC20;

    // ───────────────────────────────────────────────
    // CONSTANTS
    // ───────────────────────────────────────────────
    uint256 public constant MAX_SUPPLY = 2121;
    uint256 public constant MAX_PER_WALLET = 3;
    uint256 public constant MINT_PRICE = 0.06 ether;
    uint96 public constant MAX_ROYALTY_BPS = 1500; // 15%

    // ───────────────────────────────────────────────
    // STATE VARIABLES
    // ───────────────────────────────────────────────
    string private _baseTokenUri;
    string private _hiddenTokenUri;

    bool public revealed;
    bool public baseUriLocked;
    bool public royaltyLocked;
    bool public saleActive;

    bytes32 public provenanceHash;

    // ───────────────────────────────────────────────
    // EVENTS
    // ───────────────────────────────────────────────
    event Minted(address indexed minter, uint256 quantity);
    event Revealed(string baseUri);
    event BaseUriUpdated(string newBaseUri);
    event BaseUriLocked();
    event RoyaltyUpdated(address indexed receiver, uint96 feeNumerator);
    event RoyaltyLocked();
    event Withdrawn(address indexed to, uint256 amount);
    event HiddenUriSet(string uri);
    event ProvenanceSet(bytes32 hash);
    event ERC20Withdrawn(address indexed token, address indexed to, uint256 amount);
    event SaleStateUpdated(bool active);

    // ───────────────────────────────────────────────
    // CUSTOM ERRORS
    // ───────────────────────────────────────────────
    error InsufficientPayment();
    error AlreadyRevealed();
    error BaseUriLockedError();
    error RoyaltyLockedError();
    error InvalidRoyaltyReceiver();
    error RoyaltyFeeTooHigh();
    error NothingToWithdraw();
    error InvalidAddress();
    error ProvenanceAlreadySet();
    error ProvenanceMustBeSetBeforeMint();
    error InvalidProvenance();
    error CannotModifyHiddenUriAfterReveal();
    error MintExceedsWalletLimit();
    error MintExceedsSupply();
    error SaleNotActive();
    error InvalidBaseUri();
    error InvalidHiddenUri();
    error ProvenanceNotSet();
    error InsufficientERC20Balance();

    // ───────────────────────────────────────────────
    // METADATA LIFECYCLE
    // ───────────────────────────────────────────────
    /// @dev Metadata lifecycle:
    /// 1. All tokens show _hiddenTokenUri before reveal
    /// 2. Owner calls reveal() to switch to real metadata
    /// 3. Owner can call setBaseUri() any time while unlocked (before or after reveal) for staging or fixes
    /// 4. Owner calls lockBaseUri() to make metadata permanently immutable

    // ───────────────────────────────────────────────
    // CONSTRUCTOR
    // ───────────────────────────────────────────────
    constructor(
        string memory hiddenTokenUri,
        address royaltyReceiver,
        uint96 royaltyFeeNumerator
    ) ERC721A("DIGBI 2121", "DIGBI2121") Ownable() {
        _hiddenTokenUri = hiddenTokenUri;

        if (royaltyReceiver == address(0)) {
            royaltyReceiver = msg.sender;
        }

        if (royaltyFeeNumerator == 0 || royaltyFeeNumerator > MAX_ROYALTY_BPS) {
            royaltyFeeNumerator = 1000; // 10%
        }

        _setDefaultRoyalty(royaltyReceiver, royaltyFeeNumerator);
        emit RoyaltyUpdated(royaltyReceiver, royaltyFeeNumerator);
    }

    // ───────────────────────────────────────────────
    // MINTING
    // ───────────────────────────────────────────────

    /// @notice Mint NFTs during the public sale
    /// @dev Uses _numberMinted (lifetime mints per address), not current balance.
    ///      Users cannot mint more even if they transfer NFTs away.
    function mint(uint256 quantity)
        external
        payable
        whenNotPaused
        nonReentrant
    {
        if (!saleActive) revert SaleNotActive();
        if (provenanceHash == bytes32(0)) revert ProvenanceNotSet();
        if (quantity == 0) revert MintZeroQuantity();

        if (_numberMinted(msg.sender) + quantity > MAX_PER_WALLET) {
            revert MintExceedsWalletLimit();
        }

        uint256 minted = _totalMinted();
        if (minted + quantity > MAX_SUPPLY) revert MintExceedsSupply();

        uint256 required = MINT_PRICE * quantity;
        if (msg.value < required) revert InsufficientPayment();

        if (msg.value > required) {
            payable(msg.sender).sendValue(msg.value - required);
        }

        _safeMint(msg.sender, quantity);
        emit Minted(msg.sender, quantity);
    }

    /// @notice Owner-only minting function (for treasury, team, etc.)
    /// @dev MAX_PER_WALLET check is intentionally bypassed for owner mints. This is expected behavior.
    function ownerMint(address to, uint256 quantity) external onlyOwner {
        if (provenanceHash == bytes32(0)) revert ProvenanceNotSet();
        if (quantity == 0) revert MintZeroQuantity();

        uint256 minted = _totalMinted();
        if (minted + quantity > MAX_SUPPLY) revert MintExceedsSupply();

        _safeMint(to, quantity);
        emit Minted(to, quantity);
    }

    // ───────────────────────────────────────────────
    // METADATA
    // ───────────────────────────────────────────────

    function _baseURI() internal view override returns (string memory) {
        return _baseTokenUri;
    }

    function tokenURI(uint256 tokenId)
        public
        view
        override(ERC721A)
        returns (string memory)
    {
        if (!_exists(tokenId)) revert URIQueryForNonexistentToken();

        if (!revealed) {
            return _hiddenTokenUri;
        }

        string memory base = _baseURI();
        return bytes(base).length > 0
            ? string(abi.encodePacked(base, _toString(tokenId), ".json"))
            : "";
    }

    function setHiddenUri(string calldata uri) external onlyOwner {
        if (revealed) revert CannotModifyHiddenUriAfterReveal();
        if (bytes(uri).length == 0) revert InvalidHiddenUri();

        _hiddenTokenUri = uri;
        emit HiddenUriSet(uri);
    }

    function setBaseUri(string calldata newBaseUri) external onlyOwner {
        if (baseUriLocked) revert BaseUriLockedError();
        if (bytes(newBaseUri).length == 0) revert InvalidBaseUri();

        _baseTokenUri = newBaseUri;
        emit BaseUriUpdated(newBaseUri);
    }

    function reveal(string calldata baseUri) external onlyOwner {
        if (revealed) revert AlreadyRevealed();
        if (baseUriLocked) revert BaseUriLockedError();
        if (bytes(baseUri).length == 0) revert InvalidBaseUri();

        _baseTokenUri = baseUri;
        revealed = true;

        emit Revealed(baseUri);
        emit BaseUriUpdated(baseUri);
    }

    function lockBaseUri() external onlyOwner {
        if (baseUriLocked) revert BaseUriLockedError();
        baseUriLocked = true;
        emit BaseUriLocked();
    }

    function setProvenance(bytes32 hash) external onlyOwner {
        if (provenanceHash != bytes32(0)) revert ProvenanceAlreadySet();
        if (hash == bytes32(0)) revert InvalidProvenance();
        if (_totalMinted() != 0) revert ProvenanceMustBeSetBeforeMint();

        provenanceHash = hash;
        emit ProvenanceSet(hash);
    }

    // ───────────────────────────────────────────────
    // ROYALTIES (ERC2981)
    // ───────────────────────────────────────────────

    function setRoyalty(address receiver, uint96 feeNumerator) external onlyOwner {
        if (royaltyLocked) revert RoyaltyLockedError();
        if (receiver == address(0)) revert InvalidRoyaltyReceiver();
        if (feeNumerator == 0 || feeNumerator > MAX_ROYALTY_BPS) revert RoyaltyFeeTooHigh();

        _setDefaultRoyalty(receiver, feeNumerator);
        emit RoyaltyUpdated(receiver, feeNumerator);
    }

    function lockRoyalty() external onlyOwner {
        if (royaltyLocked) revert RoyaltyLockedError();
        royaltyLocked = true;
        emit RoyaltyLocked();
    }

    // ───────────────────────────────────────────────
    // ADMIN CONTROLS
    // ───────────────────────────────────────────────

    function setSaleActive(bool active) external onlyOwner {
        saleActive = active;
        emit SaleStateUpdated(active);
    }

    function pause() external onlyOwner {
        _pause();
    }

    function unpause() external onlyOwner {
        _unpause();
    }

    // ───────────────────────────────────────────────
    // WITHDRAWALS
    // ───────────────────────────────────────────────

    function withdraw(address payable recipient) external onlyOwner nonReentrant {
        if (recipient == address(0)) revert InvalidAddress();

        uint256 balance = address(this).balance;
        if (balance == 0) revert NothingToWithdraw();

        recipient.sendValue(balance);
        emit Withdrawn(recipient, balance);
    }

    function withdrawERC20(address token, address recipient, uint256 amount)
        external
        onlyOwner
    {
        if (token == address(0) || recipient == address(0)) revert InvalidAddress();
        if (amount == 0) revert NothingToWithdraw();

        uint256 bal = IERC20(token).balanceOf(address(this));
        if (bal < amount) {
            revert InsufficientERC20Balance();
        }

        IERC20(token).safeTransfer(recipient, amount);
        emit ERC20Withdrawn(token, recipient, amount);
    }

    // ───────────────────────────────────────────────
    // REQUIRED OVERRIDES & ERC721A FUNCTIONS
    // ───────────────────────────────────────────────

    /// @dev Required to resolve diamond inheritance between ERC721A and ERC2981
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(ERC721A, ERC2981)
        returns (bool)
    {
        return ERC721A.supportsInterface(interfaceId) || ERC2981.supportsInterface(interfaceId);
    }

    /// @dev ERC721A starts token IDs at 1
    function _startTokenId() internal pure virtual override returns (uint256) {
        return 1;
    }

    /// @notice Returns the total number of tokens in existence (not burned)
    function totalSupply() public view override returns (uint256) {
        return _totalMinted() - _totalBurned();
    }
}