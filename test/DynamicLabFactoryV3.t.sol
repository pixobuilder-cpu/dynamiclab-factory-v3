// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {DynamicLabFactoryV3, IERC8004Registry} from "../src/DynamicLabFactoryV3.sol";
import {Base64} from "solady/utils/Base64.sol";

contract MockERC8004Registry is IERC8004Registry {
    mapping(uint256 => address) private _owners;

    function setAgentOwner(uint256 agentId, address owner) external {
        _owners[agentId] = owner;
    }

    function ownerOf(uint256 agentId) external view override returns (address) {
        return _owners[agentId];
    }
}

contract DynamicLabFactoryV3Test is Test {
    DynamicLabFactoryV3 public factory;
    MockERC8004Registry public registry;

    address public owner = address(0x1);
    address public creator = address(0x2);
    address public agentOperator = address(0x3);
    address public recipient = address(0x4);
    address public attacker = address(0x5);

    string constant IRYS_GW = "https://irys.xyz";
    string constant IPFS_GW = "https://pinata.cloud";

    event MetadataUpdate(uint256 _tokenId);
    event BatchMetadataUpdate(uint256 _fromTokenId, uint256 _toTokenId);
    event MediaMinted(uint256 indexed tokenId, address indexed creator, string storageProvider, string mediaType);

    function setUp() public {
        vm.startPrank(owner);
        registry = new MockERC8004Registry();
        factory = new DynamicLabFactoryV3(address(registry), IRYS_GW, IPFS_GW);
        vm.stopPrank();
    }

    // 1. Tests mintStudioMedia (formats, providers, SVG fallback)
    function test_MintStudioMedia_AudioIpfsWithCover() public {
        vm.startPrank(creator);

        vm.expectEmit(true, true, false, true);
        emit MediaMinted(1, creator, "ipfs", "audio");
        vm.expectEmit(false, false, false, true);
        emit MetadataUpdate(1);

        uint256 tokenId = factory.mintStudioMedia(
            "Chute Celeste",
            "On-chain audio artifact",
            "ipfs",
            "bafycovercid",
            "bafyaudiocid",
            "audio",
            false
        );
        vm.stopPrank();

        assertEq(tokenId, 1);
        assertEq(factory.ownerOf(1), creator);
        assertEq(factory.nextTokenId(), 2);

        string memory uri = factory.tokenURI(1);
        assertTrue(bytes(uri).length > 30);
    }

    function test_MintStudioMedia_VideoIrysOnChainSvg() public {
        vm.prank(creator);
        uint256 tokenId = factory.mintStudioMedia(
            "Generative Video",
            "Irys permanent storage",
            "irys",
            "",
            "irysTxId123456",
            "video",
            true
        );

        assertEq(tokenId, 1);
        string memory uri = factory.tokenURI(1);
        assertTrue(bytes(uri).length > 30);
    }

    function test_MintStudioMedia_GifAndImage() public {
        vm.startPrank(creator);
        uint256 gifId = factory.mintStudioMedia("Loop", "GIF", "ipfs", "bafygif", "bafygif", "gif", false);
        uint256 imgId = factory.mintStudioMedia("Still", "PNG", "https", "https://dynamiclab.art", "", "image", false);
        vm.stopPrank();

        assertEq(gifId, 1);
        assertEq(imgId, 2);
    }

    // 2. Tests mintByAgent & contrôle d'accès registre ERC-8004
    function test_MintByAgent_Authorized() public {
        registry.setAgentOwner(42, agentOperator);

        vm.prank(agentOperator);
        uint256 tokenId = factory.mintByAgent(
            42,
            recipient,
            "Agent Artifact",
            "Minted autonomously via ERC-8004",
            "ipfs",
            "bafyagentimg",
            "bafyagentaudio",
            "audio",
            false
        );

        assertEq(tokenId, 1);
        assertEq(factory.ownerOf(1), recipient);
    }

    function test_MintByAgent_RevertUnauthorized() public {
        registry.setAgentOwner(42, agentOperator);

        vm.prank(attacker);
        vm.expectRevert("Not agent owner");
        factory.mintByAgent(
            42,
            attacker,
            "Fake",
            "Unauthorized",
            "ipfs",
            "bafyimg",
            "",
            "image",
            false
        );
    }

    // 3. Fonctions d'administration & EIP-4906
    function test_SetGateways_EmitsBatchMetadataUpdate() public {
        vm.prank(creator);
        factory.mintStudioMedia("T1", "D1", "ipfs", "cid1", "", "image", false);
        vm.prank(creator);
        factory.mintStudioMedia("T2", "D2", "ipfs", "cid2", "", "image", false);

        vm.prank(owner);
        vm.expectEmit(false, false, false, true);
        emit BatchMetadataUpdate(1, 2);
        factory.setGateways("https://irys.xyz", "https://ipfs.io");

        assertEq(factory.irysGateway(), "https://irys.xyz");
        assertEq(factory.ipfsGateway(), "https://ipfs.io");
    }

    function test_SetGateways_RevertNonOwner() public {
        vm.prank(attacker);
        vm.expectRevert();
        factory.setGateways("https://evil.com", "https://evil.com");
    }

    function test_SupportsInterface_EIP4906() public view {
        assertTrue(factory.supportsInterface(0x49064906)); // EIP-4906
        assertTrue(factory.supportsInterface(0x80ac58cd)); // ERC-721
    }

    // 4. Cas limites & Fuzzing
    function test_RevertWhenNoCoverAndNoSvg() public {
        vm.prank(creator);
        vm.expectRevert("Cover image required");
        factory.mintStudioMedia("Empty", "No cover", "ipfs", "", "bafyaudio", "audio", false);
    }

    function test_RevertTokenURI_NonExistent() public {
        vm.expectRevert("Token does not exist");
        factory.tokenURI(999);
    }

    function testFuzz_MintStudioMedia(
        string calldata name_,
        string calldata desc_,
        string calldata imageId_,
        string calldata mediaId_
    ) public {
        vm.assume(bytes(imageId_).length > 0 && bytes(imageId_).length < 128);
        vm.assume(bytes(name_).length < 128);
        vm.assume(bytes(desc_).length < 256);
        vm.assume(bytes(mediaId_).length < 128);

        vm.prank(creator);
        uint256 id = factory.mintStudioMedia(name_, desc_, "ipfs", imageId_, mediaId_, "audio", false);
        assertEq(factory.ownerOf(id), creator);
        assertTrue(bytes(factory.tokenURI(id)).length > 0);
    }
}
