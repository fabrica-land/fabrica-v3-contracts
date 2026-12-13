// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import "forge-std/Test.sol";
import {FabricaMarketplaceZone} from "../src/FabricaMarketplaceZoneV2.sol";
import {ZoneParameters, SpentItem, ReceivedItem, ItemType} from "../lib/seaport-types/src/lib/ConsiderationStructs.sol";

contract MockFabricaTokenV2 {
    struct Property {
        uint256 supply;
        string operatingAgreement;
        string definition;
        string configuration;
        address validator;
    }

    mapping(uint256 => Property) public _property;

    function setProperty(uint256 tokenId, string memory definition) external {
        _property[tokenId].definition = definition;
    }
}

contract MockERC1271SignerV2 {
    bytes4 private constant _ERC1271_MAGIC_VALUE = 0x1626ba7e;
    bytes4 private constant _INVALID_SIGNATURE_VALUE = 0xffffffff;

    mapping(bytes32 => bool) public validSignatures;

    function setValidSignature(bytes32 digest, bytes memory signature, bool valid) external {
        validSignatures[keccak256(abi.encode(digest, signature))] = valid;
    }

    function isValidSignature(bytes32 hash, bytes calldata signature) external view returns (bytes4) {
        if (validSignatures[keccak256(abi.encode(hash, signature))]) {
            return _ERC1271_MAGIC_VALUE;
        }
        return _INVALID_SIGNATURE_VALUE;
    }
}

contract FabricaMarketplaceZoneV2Test is Test {
    string internal constant DISCLOSURE_PACKAGE_ID = "12345678-1234-1234-1234-123456789012";
    uint256 internal constant SIGNER_PRIVATE_KEY = 0xA11CE;
    uint256 internal constant WRONG_SIGNER_PRIVATE_KEY = 0xDEAD;
    address internal constant AUTHORIZED_FULFILLER = address(0xB0B);
    address internal constant OTHER_FULFILLER = address(0xCAFE);

    FabricaMarketplaceZone public zone;
    MockFabricaTokenV2 public mockToken;
    MockERC1271SignerV2 public mock1271Signer;

    address internal signer;

    bytes32 private constant _EIP712_TYPE_HASH = keccak256(
        "OrderAuthorization(bytes32 orderHash,address fulfiller,uint64 expiry,string definitionUrl,string disclosurePackageId)"
    );

    function setUp() public {
        signer = vm.addr(SIGNER_PRIVATE_KEY);
        zone = new FabricaMarketplaceZone(signer);
        mockToken = new MockFabricaTokenV2();
        mock1271Signer = new MockERC1271SignerV2();
    }

    function _buildDomainSeparator(address zoneAddress) internal view returns (bytes32) {
        return keccak256(
            abi.encode(
                keccak256("EIP712Domain(string name,string version,uint256 chainId,address verifyingContract)"),
                keccak256("FabricaMarketplaceZone"),
                keccak256("1"),
                block.chainid,
                zoneAddress
            )
        );
    }

    function _buildPermissionDigest(
        address zoneAddress,
        bytes32 orderHash,
        address fulfiller,
        uint64 expiry,
        string memory definitionUrl,
        string memory disclosurePackageId
    ) internal view returns (bytes32) {
        bytes32 domainSeparator = _buildDomainSeparator(zoneAddress);
        bytes32 structHash = keccak256(
            abi.encode(
                _EIP712_TYPE_HASH,
                orderHash,
                fulfiller,
                expiry,
                keccak256(bytes(definitionUrl)),
                keccak256(bytes(disclosurePackageId))
            )
        );
        return keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
    }

    function _signPermission(
        uint256 privateKey,
        bytes32 orderHash,
        address fulfiller,
        uint64 expiry,
        string memory definitionUrl,
        string memory disclosurePackageId
    ) internal view returns (bytes memory) {
        bytes32 digest = _buildPermissionDigest(
            address(zone), orderHash, fulfiller, expiry, definitionUrl, disclosurePackageId
        );
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(privateKey, digest);
        return abi.encodePacked(r, s, v);
    }

    /// @dev V2 layout: expiry(8) | fulfiller(20) | defUrlLen(2) | defUrl(N) | dpId(36) | signature.
    function _buildExtraData(
        uint64 expiry,
        address fulfiller,
        string memory definitionUrl,
        string memory disclosurePackageId,
        bytes memory signature
    ) internal pure returns (bytes memory) {
        bytes memory defUrlBytes = bytes(definitionUrl);
        require(defUrlBytes.length <= type(uint16).max, "definitionUrl too long");
        require(bytes(disclosurePackageId).length == 36, "disclosurePackageId must be 36 bytes");
        return abi.encodePacked(
            expiry, fulfiller, uint16(defUrlBytes.length), defUrlBytes, bytes(disclosurePackageId), signature
        );
    }

    function _buildZoneParameters(
        bytes32 orderHash,
        address fulfiller,
        bytes memory extraData,
        address tokenAddress,
        uint256 tokenId
    ) internal view returns (ZoneParameters memory) {
        SpentItem[] memory offer = new SpentItem[](1);
        offer[0] = SpentItem({itemType: ItemType.ERC1155, token: tokenAddress, identifier: tokenId, amount: 1});

        bytes32[] memory orderHashes = new bytes32[](1);
        orderHashes[0] = orderHash;

        return ZoneParameters({
            orderHash: orderHash,
            fulfiller: fulfiller,
            offerer: address(0),
            offer: offer,
            consideration: new ReceivedItem[](0),
            extraData: extraData,
            orderHashes: orderHashes,
            startTime: block.timestamp,
            endTime: block.timestamp + 1 days,
            zoneHash: bytes32(0)
        });
    }

    function testAuthorizeAndValidateOrder_ValidSignatureNoDefinitionUrl() public view {
        bytes32 orderHash = keccak256("v2_valid_order");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "";

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        assertEq(zone.authorizeOrder(params), FabricaMarketplaceZone.authorizeOrder.selector);
        assertEq(zone.validateOrder(params), FabricaMarketplaceZone.validateOrder.selector);
    }

    function testAuthorizeOrder_ValidSignatureWithDefinitionUrl() public {
        bytes32 orderHash = keccak256("v2_valid_with_def_url");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "ipfs://QmTestV2Definition123";
        uint256 tokenId = 42;

        mockToken.setProperty(tokenId, definitionUrl);

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), tokenId);

        assertEq(zone.authorizeOrder(params), FabricaMarketplaceZone.authorizeOrder.selector);
    }

    function testRevert_FulfillerMismatch() public {
        bytes32 orderHash = keccak256("v2_fulfiller_mismatch");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "";

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, OTHER_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("Fulfiller not authorized");
        zone.authorizeOrder(params);

        vm.expectRevert("Fulfiller not authorized");
        zone.validateOrder(params);
    }

    function testRevert_FulfillerSwappedInExtraDataFailsSignature() public {
        bytes32 orderHash = keccak256("v2_fulfiller_swapped");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "";

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, OTHER_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, OTHER_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("Bad oracle sig");
        zone.authorizeOrder(params);
    }

    function testRevert_ExtraDataShorterThan66Bytes() public {
        bytes32 orderHash = keccak256("v2_short_extra_data");

        ZoneParameters memory params65 =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, new bytes(65), address(mockToken), 1);
        vm.expectRevert("extraData too short");
        zone.authorizeOrder(params65);

        ZoneParameters memory params8 =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, hex"0000000000000000", address(mockToken), 1);
        vm.expectRevert("extraData too short");
        zone.authorizeOrder(params8);
    }

    function testRevert_ExtraDataTooShortForDefinitionUrl() public {
        bytes32 orderHash = keccak256("v2_short_for_def_url");
        uint64 expiry = uint64(block.timestamp + 1 hours);

        // 8 (expiry) + 20 (fulfiller) + 2 (defUrlLen = 5) + 36 (padding) = 66 bytes,
        // which passes the 66-byte floor but is 5 bytes short of dpIdEnd (71).
        bytes memory extraData = abi.encodePacked(expiry, AUTHORIZED_FULFILLER, uint16(5), bytes(DISCLOSURE_PACKAGE_ID));
        assertEq(extraData.length, 66);

        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("extraData too short for definition URL");
        zone.authorizeOrder(params);
    }

    function testRevert_WrongSigner() public {
        bytes32 orderHash = keccak256("v2_wrong_signer");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "";

        bytes memory wrongSignature = _signPermission(
            WRONG_SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, wrongSignature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("Bad oracle sig");
        zone.authorizeOrder(params);
    }

    function testRevert_ExpiredSignature() public {
        bytes32 orderHash = keccak256("v2_expired");
        uint64 expiry = uint64(block.timestamp - 1);
        string memory definitionUrl = "";

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("Oracle signature expired");
        zone.authorizeOrder(params);
    }

    function testRevert_ExpiryTooFar() public {
        bytes32 orderHash = keccak256("v2_expiry_too_far");
        uint64 expiry = uint64(block.timestamp + 8 days);
        string memory definitionUrl = "";

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        vm.expectRevert("Expiry too far");
        zone.authorizeOrder(params);
    }

    function testRevert_DefinitionUrlMismatch() public {
        bytes32 orderHash = keccak256("v2_def_url_mismatch");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory signedDefUrl = "ipfs://QmSignedV2";
        uint256 tokenId = 42;

        mockToken.setProperty(tokenId, "ipfs://QmOnchainV2");

        bytes memory signature = _signPermission(
            SIGNER_PRIVATE_KEY, orderHash, AUTHORIZED_FULFILLER, expiry, signedDefUrl, DISCLOSURE_PACKAGE_ID
        );
        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, signedDefUrl, DISCLOSURE_PACKAGE_ID, signature);
        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), tokenId);

        vm.expectRevert("Definition URL mismatch");
        zone.authorizeOrder(params);
    }

    function testERC1271Signer_AcceptsExact66ByteMinimumExtraData() public {
        FabricaMarketplaceZone contractSignerZone = new FabricaMarketplaceZone(address(mock1271Signer));
        bytes32 orderHash = keccak256("v2_erc1271_min_len");
        uint64 expiry = uint64(block.timestamp + 1 hours);
        string memory definitionUrl = "";
        bytes memory emptySig = "";

        bytes32 digest = _buildPermissionDigest(
            address(contractSignerZone), orderHash, AUTHORIZED_FULFILLER, expiry, definitionUrl, DISCLOSURE_PACKAGE_ID
        );
        mock1271Signer.setValidSignature(digest, emptySig, true);

        bytes memory extraData =
            _buildExtraData(expiry, AUTHORIZED_FULFILLER, definitionUrl, DISCLOSURE_PACKAGE_ID, emptySig);
        assertEq(extraData.length, 66);

        ZoneParameters memory params =
            _buildZoneParameters(orderHash, AUTHORIZED_FULFILLER, extraData, address(mockToken), 1);

        assertEq(contractSignerZone.authorizeOrder(params), FabricaMarketplaceZone.authorizeOrder.selector);
        assertEq(contractSignerZone.validateOrder(params), FabricaMarketplaceZone.validateOrder.selector);
    }
}
