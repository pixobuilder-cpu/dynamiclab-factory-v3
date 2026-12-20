// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "solady/tokens/ERC721.sol";
import {Ownable} from "solady/auth/Ownable.sol";
import {ReentrancyGuard} from "solady/utils/ReentrancyGuard.sol";
import {Base64} from "solady/utils/Base64.sol";
import {LibString} from "solady/utils/LibString.sol";

interface IERC8004Registry {
    function ownerOf(uint256 agentId) external view returns (address);
}

contract DynamicLabFactoryV3 is ERC721, Ownable, ReentrancyGuard {
    using LibString for uint256;

    // Règle OpenSea #4 : Événements EIP-4906 obligatoires
    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);
    event MediaMinted(uint256 indexed tokenId, address indexed creator, string storageProvider, string mediaType);

    struct TokenMedia {
        string name;
        string description;
        string storageProvider; // "ipfs", "irys", "https"
        string imageId;         // CID Pinata ou TX Irys de l'image choisie par l'utilisateur
        string mediaId;         // CID Pinata ou TX Irys du son/vidéo/GIF (vide si image seule)
        string mediaType;       // "audio", "video", "gif", "image"
        bool useOnChainSvg;     // Fallback SVG si l'utilisateur n'a pas fourni d'image
    }

    uint256 public nextTokenId = 1;
    IERC8004Registry public immutable identityRegistry;

    // Règle OpenSea #1 : Passerelles complètes avec sous-domaine et chemin final
    string public irysGateway;
    string public ipfsGateway;

    mapping(uint256 => TokenMedia) public tokenMedia;

    constructor(
        address _erc8004Registry,
        string memory _initialIrysGateway,
        string memory _initialIpfsGateway
    ) {
        _initializeOwner(msg.sender);
        identityRegistry = IERC8004Registry(_erc8004Registry);
        irysGateway = _initialIrysGateway;
        ipfsGateway = _initialIpfsGateway;
    }

    function name() public pure override returns (string memory) {
        return "DynamicLab Studio";
    }

    function symbol() public pure override returns (string memory) {
        return "DLAB";
    }

    function setGateways(string calldata newIrysGateway, string calldata newIpfsGateway) external onlyOwner {
        irysGateway = newIrysGateway;
        ipfsGateway = newIpfsGateway;
        if (nextTokenId > 1) {
            emit BatchMetadataUpdate(1, nextTokenId - 1);
        }
    }

    /**
     * @notice Fonction publique autonome pour NFT Studio : Image utilisateur + Son/Vidéo/GIF utilisateur
     */
    function mintStudioMedia(
        string calldata name_,
        string calldata description_,
        string calldata storageProvider_,
        string calldata imageId_,
        string calldata mediaId_,
        string calldata mediaType_,
        bool useOnChainSvg_
    ) external nonReentrant returns (uint256 tokenId) {
        return _internalMint(msg.sender, name_, description_, storageProvider_, imageId_, mediaId_, mediaType_, useOnChainSvg_);
    }

    /**
     * @notice Fonction réservée aux agents enregistrés sur ERC-8004
     */
    function mintByAgent(
        uint256 agentId,
        address recipient,
        string calldata name_,
        string calldata description_,
        string calldata storageProvider_,
        string calldata imageId_,
        string calldata mediaId_,
        string calldata mediaType_,
        bool useOnChainSvg_
    ) external nonReentrant returns (uint256 tokenId) {
        require(identityRegistry.ownerOf(agentId) == msg.sender, "Not agent owner");
        return _internalMint(recipient, name_, description_, storageProvider_, imageId_, mediaId_, mediaType_, useOnChainSvg_);
    }

    function _internalMint(
        address to,
        string calldata name_,
        string calldata description_,
        string calldata storageProvider_,
        string calldata imageId_,
        string calldata mediaId_,
        string calldata mediaType_,
        bool useOnChainSvg_
    ) internal returns (uint256 tokenId) {
        require(useOnChainSvg_ || bytes(imageId_).length > 0, "Cover image required");

        tokenId = nextTokenId++;
        tokenMedia[tokenId] = TokenMedia({
            name: name_,
            description: description_,
            storageProvider: storageProvider_,
            imageId: imageId_,
            mediaId: mediaId_,
            mediaType: mediaType_,
            useOnChainSvg: useOnChainSvg_
        });

        _mint(to, tokenId);
        emit MediaMinted(tokenId, to, storageProvider_, mediaType_);
        emit MetadataUpdate(tokenId);
    }

    function _resolveUri(
        string memory provider,
        string memory id,
        string memory mediaType,
        bool isAnimation
    ) internal view returns (string memory) {
        if (bytes(id).length == 0) return "";

        string memory baseUrl;
        bytes32 pHash = keccak256(bytes(provider));

        if (pHash == keccak256("irys")) {
            baseUrl = string(abi.encodePacked(irysGateway, id));
        } else if (pHash == keccak256("ipfs")) {
            baseUrl = string(abi.encodePacked(ipfsGateway, id));
        } else {
            baseUrl = id;
        }

        // Règle OpenSea #3 : Indice explicite d'extension pour activer le lecteur natif OpenSea
        if (false && isAnimation) {
            bytes32 tHash = keccak256(bytes(mediaType));
            if (tHash == keccak256("audio")) {
                return string(abi.encodePacked(baseUrl, "?filename=track.mp3"));
            } else if (tHash == keccak256("video")) {
                return string(abi.encodePacked(baseUrl, "?filename=video.mp4"));
            } else if (tHash == keccak256("gif")) {
                return string(abi.encodePacked(baseUrl, "?filename=anim.gif"));
            }
        }
        return baseUrl;
    }

    function renderSvg(uint256 tokenId) public pure returns (string memory) {
        uint256 seed = uint256(keccak256(abi.encodePacked(tokenId)));
        uint256 radiusOffset = seed % 15;
        uint256 outerR = 135 + radiusOffset;
        uint256 bodyR = 110 + (radiusOffset / 2);

        string memory svg = string(
            abi.encodePacked(
                '<svg xmlns="http://w3.org" viewBox="0 0 500 500" width="100%" height="100%">',
                '<defs><radialGradient id="bg" cx="50%" cy="50%" r="75%"><stop offset="0%" stop-color="#0f172a"/><stop offset="100%" stop-color="#020617"/></radialGradient>',
                '<radialGradient id="drum" cx="45%" cy="40%" r="60%"><stop offset="0%" stop-color="#38bdf8" stop-opacity="0.9"/><stop offset="100%" stop-color="#0c4a6e" stop-opacity="0.95"/></radialGradient></defs>',
                '<rect width="100%" height="100%" fill="url(#bg)"/>',
                '<circle cx="250" cy="250" r="', outerR.toString(), '" fill="none" stroke="#38bdf8" stroke-width="1.5" stroke-dasharray="4 6" opacity="0.45"/>',
                '<circle cx="250" cy="250" r="', bodyR.toString(), '" fill="url(#drum)" stroke="#7dd3fc" stroke-width="2.5"/>',
                '<ellipse cx="250" cy="250" rx="36" ry="32" fill="#0284c7" stroke="#e0f2fe" stroke-width="2"/>',
                '<text x="250" y="445" font-family="monospace" font-size="12" fill="#94a3b8" text-anchor="middle" letter-spacing="2">DYNAMICLAB #', tokenId.toString(), '</text>',
                '<text x="250" y="465" font-family="monospace" font-size="10" fill="#0284c7" text-anchor="middle">AUTONOMOUS BASE + IPFS/IRYS</text></svg>'
            )
        );
        return string(abi.encodePacked("data:image/svg+xml;base64,", Base64.encode(bytes(svg))));
    }

    function tokenURI(uint256 tokenId) public view override returns (string memory) {
        require(_exists(tokenId), "Token does not exist");
        TokenMedia memory meta = tokenMedia[tokenId];

        // Règle OpenSea #2 : Image directe dans "image", flux média direct dans "animation_url"
        string memory imageField = meta.useOnChainSvg
            ? renderSvg(tokenId)
            : _resolveUri(meta.storageProvider, meta.imageId, meta.mediaType, false);

        string memory resolvedMedia = _resolveUri(meta.storageProvider, meta.mediaId, meta.mediaType, true);
        string memory animationField = bytes(resolvedMedia).length > 0
            ? string(abi.encodePacked('"animation_url":"', resolvedMedia, '",'))
            : "";

        string memory json = string(
            abi.encodePacked(
                '{"name":"', meta.name, ' #', tokenId.toString(), '",',
                '"description":"', meta.description, '",',
                '"image":"', imageField, '",',
                animationField,
                '"attributes":[',
                    '{"trait_type":"Media Type","value":"', meta.mediaType, '"},',
                    '{"trait_type":"Storage","value":"', meta.storageProvider, '"},',
                    '{"trait_type":"Platform","value":"DynamicLab Studio"}',
                ']}'
            )
        );
        return string(abi.encodePacked("data:application/json;base64,", Base64.encode(bytes(json))));
    }

    function supportsInterface(bytes4 interfaceId) public view override returns (bool) {
        return interfaceId == bytes4(0x49064906) || super.supportsInterface(interfaceId);
    }
}
