// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script, console2} from "forge-std/Script.sol";
import {LaunchToken} from "../src/LaunchToken.sol";
import {TokenPresale} from "../src/TokenPresale.sol";

/**
 * @title Deploy
 * @notice Deploys {LaunchToken} and {TokenPresale}, then mints the hard-cap inventory to the sale.
 * @dev Reads secrets and RPC from the environment. Never hardcode a private key.
 *
 * Required:
 *   PRIVATE_KEY            Deployer key (hex, with or without 0x)
 *
 * Optional overrides (defaults are testnet-safe demo parameters):
 *   TOKEN_NAME             default "Aperture"
 *   TOKEN_SYMBOL           default "APTR"
 *   TOKEN_CAP              default 1_000_000 ether
 *   PRESALE_RATE           default 10_000 ether   (10,000 APTR per 1 ETH)
 *   SALE_DURATION          default 7 days         (seconds)
 *   SALE_START_DELAY       default 120            (seconds from now)
 *   SOFT_CAP               default 10 ether
 *   HARD_CAP               default 50 ether
 *   MIN_CONTRIBUTION       default 0.05 ether
 *   MAX_CONTRIBUTION       default 5 ether
 *
 * Base Sepolia:
 *   forge script script/Deploy.s.sol:Deploy --rpc-url $BASE_SEPOLIA_RPC_URL --broadcast --verify
 *
 * Ethereum Sepolia:
 *   forge script script/Deploy.s.sol:Deploy --rpc-url $SEPOLIA_RPC_URL --broadcast --verify
 */
contract Deploy is Script {
    struct SaleConfig {
        string name;
        string symbol;
        uint256 cap;
        uint256 rate;
        uint256 startTime;
        uint256 endTime;
        uint256 softCap;
        uint256 hardCap;
        uint256 minContribution;
        uint256 maxContribution;
        uint256 inventory;
    }

    function run() external returns (LaunchToken token, TokenPresale presale) {
        uint256 deployerKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerKey);
        SaleConfig memory cfg = _loadConfig();

        vm.startBroadcast(deployerKey);

        token = new LaunchToken(cfg.name, cfg.symbol, cfg.cap, deployer);
        presale = new TokenPresale(
            token,
            cfg.rate,
            cfg.startTime,
            cfg.endTime,
            cfg.softCap,
            cfg.hardCap,
            cfg.minContribution,
            cfg.maxContribution,
            deployer
        );
        token.mint(address(presale), cfg.inventory);

        vm.stopBroadcast();

        _logDeployment(deployer, token, presale, cfg);
    }

    function _loadConfig() internal view returns (SaleConfig memory cfg) {
        cfg.name = vm.envOr("TOKEN_NAME", string("Aperture"));
        cfg.symbol = vm.envOr("TOKEN_SYMBOL", string("APTR"));
        cfg.cap = vm.envOr("TOKEN_CAP", uint256(1_000_000 ether));
        cfg.rate = vm.envOr("PRESALE_RATE", uint256(10_000 ether));
        uint256 startDelay = vm.envOr("SALE_START_DELAY", uint256(120));
        uint256 duration = vm.envOr("SALE_DURATION", uint256(7 days));
        cfg.startTime = block.timestamp + startDelay;
        cfg.endTime = cfg.startTime + duration;
        cfg.softCap = vm.envOr("SOFT_CAP", uint256(10 ether));
        cfg.hardCap = vm.envOr("HARD_CAP", uint256(50 ether));
        cfg.minContribution = vm.envOr("MIN_CONTRIBUTION", uint256(0.05 ether));
        cfg.maxContribution = vm.envOr("MAX_CONTRIBUTION", uint256(5 ether));
        cfg.inventory = (cfg.hardCap * cfg.rate) / 1 ether;
    }

    function _logDeployment(address deployer, LaunchToken token, TokenPresale presale, SaleConfig memory cfg)
        internal
        view
    {
        console2.log("Network chain id:", block.chainid);
        console2.log("Deployer:", deployer);
        console2.log("LaunchToken:", address(token));
        console2.log("TokenPresale:", address(presale));
        console2.log("Sale inventory minted:", cfg.inventory);
        console2.log("Start:", cfg.startTime);
        console2.log("End:", cfg.endTime);
    }
}
