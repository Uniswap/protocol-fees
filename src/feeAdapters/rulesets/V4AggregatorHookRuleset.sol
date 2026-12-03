// SPDX-License-Identifier: MIT
pragma solidity ^0.8.26;

import {Owned} from "solmate/src/auth/Owned.sol";
import {PoolKey} from "v4-core/types/PoolKey.sol";
import {Currency} from "v4-core/types/Currency.sol";
import {ProtocolFeeLibrary} from "v4-core/libraries/ProtocolFeeLibrary.sol";
import {IV4ProtocolFeeRuleset} from "../../interfaces/IV4FeePolicy.sol";
import {IV4AggregatorHookRuleset} from "../../interfaces/IV4AggregatorHookRuleset.sol";
import {
  IAggregatorHookProtocolFees
} from "../../interfaces/external/IAggregatorHookProtocolFees.sol";

/// @title V4AggregatorHookRuleset
/// @notice A protocol fee ruleset for aggregator hooks. A stable pair pays the stable pair fee.
/// All other pairs pay the volatile pair fee.
/// @dev The fees are set at deployment and cannot change. The owner can change the IDs.
/// @custom:security-contact security@uniswap.org
contract V4AggregatorHookRuleset is IV4AggregatorHookRuleset, Owned {
  /// @inheritdoc IV4AggregatorHookRuleset
  uint24 public immutable VOLATILE_PAIR_FEE;

  /// @inheritdoc IV4AggregatorHookRuleset
  uint24 public immutable STABLE_PAIR_FEE;

  /// @inheritdoc IV4AggregatorHookRuleset
  mapping(Currency currency => bytes32) public id;

  /// @param owner The address that can change the IDs.
  /// @param volatilePairFee The target fee that the hook charges in each direction on a pair that
  /// is not a stable pair, in pips, after the multiplier has been applied. The hook can charge
  /// less, because the division by the multiplier rounds down and the result has a maximum.
  /// @param stablePairFee The target fee that the hook charges in each direction on a stable pair,
  /// in pips, after the multiplier has been applied. The hook can charge less, because the
  /// division by the multiplier rounds down and the result has a maximum.
  /// @param ids The currencies on this chain that have an ID, and their IDs. Currencies with the
  /// same ID are stable pairs. A currency can be the native currency.
  constructor(address owner, uint24 volatilePairFee, uint24 stablePairFee, CurrencyId[] memory ids)
    Owned(owner)
  {
    VOLATILE_PAIR_FEE = volatilePairFee;
    STABLE_PAIR_FEE = stablePairFee;

    uint256 len = ids.length;
    for (uint256 i; i < len; ++i) {
      CurrencyId memory entry = ids[i];
      if (entry.id == bytes32(0)) revert ZeroId(entry.currency);
      if (id[entry.currency] != bytes32(0)) revert DuplicateCurrency(entry.currency);
      _setCurrencyId(entry.currency, entry.id);
    }
  }

  /// @inheritdoc IV4AggregatorHookRuleset
  function isStablePair(Currency currencyA, Currency currencyB) public view returns (bool) {
    bytes32 idA = id[currencyA];
    return idA != bytes32(0) && idA == id[currencyB];
  }

  /// @inheritdoc IV4ProtocolFeeRuleset
  /// @dev Returns the fee divided by the hook's multiplier, rounded down, in each direction. If
  /// that is more than MAX_PROTOCOL_FEE, returns MAX_PROTOCOL_FEE. Reverts if the multiplier is
  /// zero, or if the multiplier is more than a fee that is not zero. A fee of zero returns zero.
  function getProtocolFee(PoolKey calldata key) external view returns (uint24) {
    uint24 fee = isStablePair(key.currency0, key.currency1) ? STABLE_PAIR_FEE : VOLATILE_PAIR_FEE;

    uint24 multiplier = IAggregatorHookProtocolFees(address(key.hooks)).protocolFeeMultiplier();
    if (multiplier == 0) revert ZeroMultiplier(address(key.hooks));
    if (fee != 0 && multiplier > fee) {
      revert MultiplierAboveFee(address(key.hooks), multiplier, fee);
    }

    uint24 perDirection = fee / multiplier;
    if (perDirection > ProtocolFeeLibrary.MAX_PROTOCOL_FEE) {
      perDirection = ProtocolFeeLibrary.MAX_PROTOCOL_FEE;
    }
    return (perDirection << 12) | perDirection;
  }

  /// @inheritdoc IV4AggregatorHookRuleset
  function setCurrencyId(Currency currency, bytes32 _id) external onlyOwner {
    _setCurrencyId(currency, _id);
  }

  /// @dev Sets the ID of a currency.
  function _setCurrencyId(Currency currency, bytes32 _id) internal {
    emit CurrencyIdUpdated(currency, _id);
    id[currency] = _id;
  }
}
