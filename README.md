# DIGBI 2121 — Core Contract

This repository contains the final, Hacken-audited Solidity source code for the **DIGBI 2121** NFT collection.

It is published for transparency, independent review, and verification. It is **reference only** — the deployed contract on Ethereum mainnet is non-upgradeable and is the single source of truth. This repository is not intended to be redeployed.

---

## Collection Summary

DIGBI 2121 is a fixed-supply, blind-mint ERC-721A collection of 2,121 hand-drawn digital artifacts created by F.Digbi. Tokens mint under a shared hidden placeholder and switch to their final per-token metadata via a one-time on-chain reveal. After reveal, the base URI and royalty configuration can each be permanently locked.

| Parameter | Specification |
| :--- | :--- |
| **Name** | DIGBI 2121 |
| **Symbol** | DIGBI2121 |
| **Standard** | ERC-721A |
| **Network** | Ethereum Mainnet |
| **Max Supply** | 2,121 |
| **Mint Price** | 0.06 ETH |
| **Max Per Wallet** | 3 (public mint, lifetime) |
| **Royalties** | ERC-2981, capped at 15% (lockable) |
| **Solidity Version** | 0.8.20 |
| **Upgradeability** | None — non-upgradeable, non-custodial |
| **Token IDs** | Start at 1 |

The deployed contract address and verified Etherscan link will be published on the official website (`digbiworld.com` → Collections → Provenance) once the mainnet launch transaction is confirmed. This README will be updated at that time.

---

## 100% Human-Made Art (HMA)

Every visual trait in DIGBI 2121 was illustrated by hand by F.Digbi in **Krita**. No generative image models, diffusion tools, or AI systems were used at any stage of creation. Individual hand-drawn layers — eyes, mouths, clothing, gestures, symbols, textures — were composed into 2,121 final artworks through a deterministic Python pipeline.

The system generated *arrangement*. Authorship remained entirely human. The brushwork, micro-corrections, and small asymmetries are visible in the final artwork as evidence of process.

---

## Independent Security Audit

The contract in this repository was audited by **[Hacken](https://hacken.io/)**.

| Attribute | Detail |
| :--- | :--- |
| **Auditor** | Hacken |
| **Audited By** | Khrystyna Tkachuk |
| **Approved By** | Kornel Świątłowski |
| **Platform** | Ethereum |
| **Language** | Solidity |
| **Tags** | Non-fungible Token, ERC-721, Token Sales, Centralization |
| **Methodology** | https://docs.hacken.io/methodologies/smart-contracts |
| **Preliminary Report**| 21/04/2026 |
| **Final Report** | 30/04/2026 |
| **Final Commit** | `63bf613` |

**Findings summary:** 6 total — 6 resolved, 0 accepted, 0 mitigated (1 medium, 1 low, 4 observation).

The full audit report is published on the official website.

### Documentation & code quality (auditor's assessment)
- Functional requirements, technical description, run instructions, and technical specification provided.
- NatSpec documentation sufficient.
- Code leverages OpenZeppelin contracts and follows established patterns.

---

## Contract Overview

`Digbi2121.sol` implements a standard NFT drop lifecycle:

1. After deployment, all tokens display a shared **hidden** metadata URI.
2. The owner activates the public sale; users mint at **0.06 ETH** up to **3 per wallet**.
3. The owner may mint tokens for free via a separate `ownerMint()` function at any time (no per-wallet cap, still bound by `MAX_SUPPLY`).
4. The owner calls the one-time `reveal()` function, switching all `tokenURI`s from the hidden placeholder to real per-token metadata.
5. The owner may then independently and permanently lock the base URI and the royalty configuration.

### Owner capabilities (centralization disclosure)

The contract uses OpenZeppelin's `Ownable` pattern with a single privileged owner role. The owner can:

- Mint up to `MAX_SUPPLY` via `ownerMint()` to arbitrary recipients.
- Enable / disable public minting via `setSaleActive()`.
- Pause / unpause the contract (pause disables `mint()` only — not `ownerMint()` or transfers).
- Set the hidden metadata URI via `setHiddenUri()`.
- Reveal the collection via `reveal()` (one-way switch).
- Update the base URI via `setBaseUri()` until locked.
- Permanently lock the base URI via `lockBaseUri()`.
- Set the provenance hash via `setProvenance()` (one-time write).
- Update royalty receiver and fee via `setRoyalty()` (≤ 15%) until locked.
- Permanently lock royalty settings via `lockRoyalty()`.
- Withdraw ETH via `withdraw()` to an arbitrary recipient.
- Rescue stuck ERC-20 tokens via `withdrawERC20()`.

### Immutability guarantees (post-reveal, post-lock)

Once `reveal()` is called and `lockBaseUri()` / `lockRoyalty()` are invoked, the following become cryptographically immutable:

- Metadata cannot be altered
- Artwork cannot be replaced
- Traits cannot be modified
- Rarity cannot be manipulated
- Supply cannot change
- Royalty configuration cannot change

---

## Provenance

The collection provenance hash is a SHA-256 fingerprint generated from the complete, finalized collection in its exact reveal order, committed on-chain via `setProvenance()` before any mint.

**Collection Provenance Hash**
`0x3df9328e6dfa5a0318f1d2b35eb0695a9879447262e707299d6990078cad576a`

**Format:** SHA-256 of the concatenation of all 2,121 lowercase hex SHA-256 strings, in token order (1 → 2,121), with no separators and no filenames (135,744 characters total).

The per-token verification manifest (`individual_hashes.txt`) and full verification instructions are published on the official website under **Collections → Provenance**.

---

## Dependencies

- [Chiru Labs — ERC721A](https://github.com/chiru-labs/ERC721A)
- [OpenZeppelin Contracts](https://github.com/OpenZeppelin/openzeppelin-contracts): `Ownable`, `Pausable`, `ReentrancyGuard`, `ERC2981`, `Address`, `SafeERC20`

---

## Repository Structure

```text
.
├── contract/
│   └── Digbi2121.sol    # Final, audited smart contract source code
├── README.md
└── LICENSE