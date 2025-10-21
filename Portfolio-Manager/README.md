# Intelligent Portfolio Rebalancer

A sophisticated DeFi portfolio management smart contract for the Stacks blockchain that automatically rebalances assets across multiple yield-generating pools using configurable strategies and AI-driven allocation recommendations.

## Overview

This contract enables autonomous portfolio management by dynamically allocating assets across registered yield pools based on predefined strategies or AI-optimized recommendations. It includes built-in safety mechanisms, access controls, and comprehensive monitoring capabilities.

## Key Features

- **Multi-Strategy Support**: Conservative, Balanced, Aggressive, and AI-Optimized allocation strategies
- **Automated Rebalancing**: Periodic rebalancing based on allocation drift detection
- **Oracle Integration**: External AI oracles can submit allocation recommendations
- **Access Control**: Role-based permissions for contract owner, oracles, and rebalancing agents
- **Safety Mechanisms**: Cooldown periods, slippage tolerance, emergency controls
- **Comprehensive Logging**: Detailed event tracking for all operations

## Contract Architecture

### Constants

**Error Codes**
- `ERR-OWNER-ONLY` (200): Operation restricted to contract owner
- `ERR-UNAUTHORIZED-ACCESS` (201): Unauthorized access attempt
- `ERR-INVALID-POOL-ID` (202): Invalid pool identifier
- `ERR-INSUFFICIENT-BALANCE` (203): Insufficient balance for operation
- `ERR-REBALANCING-DISABLED` (204): Rebalancing is currently paused
- `ERR-INVALID-ALLOCATION-PERCENTAGE` (205): Allocation exceeds valid range
- `ERR-SLIPPAGE-TOLERANCE-EXCEEDED` (206): Slippage threshold exceeded
- `ERR-COOLDOWN-PERIOD-ACTIVE` (207): Cooldown period still active
- `ERR-INVALID-ORACLE-ADDRESS` (208): Invalid oracle address
- `ERR-STALE-ORACLE-DATA` (209): Oracle data is outdated
- `ERR-TRANSFER-OPERATION-FAILED` (210): Transfer operation failed
- `ERR-POOL-ALREADY-EXISTS` (211): Pool already registered
- `ERR-INVALID-ADDRESS` (212): Invalid address provided
- `ERR-INVALID-VALUE` (213): Invalid value provided

**Strategy Types**
- `strategy-conservative` (1): 60% stable, 30% moderate, 10% high-risk
- `strategy-balanced` (2): 40% stable, 40% moderate, 20% high-risk
- `strategy-aggressive` (3): Custom aggressive allocation
- `strategy-ai-optimized` (4): AI-driven dynamic allocation

**Configuration Parameters**
- `basis-points-total`: 10,000 (100%)
- `default-cooldown-blocks`: 144 blocks
- `allocation-drift-threshold`: 200 basis points (2%)
- `default-slippage-tolerance`: 500 basis points (5%)
- `default-rebalancing-fee`: 50 basis points (0.5%)
- `max-cooldown-blocks`: 10,000 blocks
- `max-portfolio-value`: 1,000,000,000,000

## Data Structures

### Yield Pool Registration
```clarity
{
  pool-contract-address: principal,
  target-allocation-bps: uint,
  current-allocation-bps: uint,
  minimum-allocation-bps: uint,
  maximum-allocation-bps: uint,
  last-recorded-yield: uint,
  is-pool-active: bool
}
```

### AI Allocation Recommendations
```clarity
{
  target-pool-id: uint,
  suggested-allocation-bps: uint,
  recommendation-confidence: uint,
  recommendation-timestamp: uint,
  allocation-rationale: (string-ascii 256)
}
```

### Rebalance Execution Log
```clarity
{
  execution-block-height: uint,
  strategy-type-used: uint,
  affected-pool-ids: (list 10 uint),
  total-assets-moved: uint,
  transaction-gas-cost: uint
}
```

## Core Functions

### Read-Only Functions

**get-rebalancing-configuration**
Returns current contract configuration including pause status, active strategy, cooldown settings, and total assets.

**get-yield-pool-details (pool-identifier)**
Retrieves complete details for a registered yield pool.

**get-current-pool-balance (pool-identifier)**
Returns the current asset balance for a specific pool.

**check-if-rebalancing-needed**
Evaluates whether rebalancing is currently needed based on cooldown period and allocation drift.

**compute-total-allocation-drift**
Calculates total allocation drift across all pools.

**get-ai-allocation-recommendation (pool-identifier)**
Retrieves AI-generated allocation recommendation for a pool.

**verify-oracle-authorization (oracle-address)**
Checks if an address is authorized as an oracle.

**verify-agent-authorization (agent-address)**
Checks if an address is authorized as a rebalancing agent.

### Public Functions

#### Pool Management

**register-new-yield-pool**
```clarity
(register-new-yield-pool 
  (pool-identifier uint) 
  (pool-contract principal) 
  (target-allocation uint) 
  (minimum-allocation uint) 
  (maximum-allocation uint))
```
Registers a new yield pool with specified allocation parameters. Only callable by contract owner.

#### Rebalancing Operations

**execute-portfolio-rebalancing**
Executes a full portfolio rebalancing based on the active strategy. Requires authorization and respects cooldown periods.

**automated-rebalancing-trigger**
Automated trigger that checks conditions and executes rebalancing if needed. Only callable by authorized agents.

**force-emergency-rebalancing**
```clarity
(force-emergency-rebalancing 
  (emergency-allocations (list 10 {pool-id: uint, allocation: uint})))
```
Emergency rebalancing function that bypasses cooldown periods. Owner-only.

#### Oracle Functions

**submit-oracle-allocation-recommendation**
```clarity
(submit-oracle-allocation-recommendation 
  (pool-identifier uint) 
  (suggested-allocation uint) 
  (confidence-score uint) 
  (reasoning-text (string-ascii 256)))
```
Allows authorized oracles to submit AI-generated allocation recommendations.

#### Access Control

**grant-oracle-authorization (oracle-address)**
Authorizes an address to submit oracle recommendations.

**revoke-oracle-authorization (oracle-address)**
Revokes oracle authorization from an address.

**grant-agent-authorization (agent-address)**
Authorizes an address to trigger automated rebalancing.

**revoke-agent-authorization (agent-address)**
Revokes rebalancing agent authorization.

#### Configuration

**update-portfolio-strategy (new-strategy)**
Updates the active allocation strategy (1-4).

**configure-cooldown-period (new-cooldown-blocks)**
Sets the minimum blocks between rebalancing operations.

**configure-slippage-tolerance (new-slippage-bps)**
Sets maximum acceptable slippage in basis points.

**disable-rebalancing-operations**
Pauses all rebalancing operations.

**enable-rebalancing-operations**
Resumes rebalancing operations.

**update-portfolio-total-value (new-total-value)**
Updates the total portfolio value. Callable by owner or authorized agents.

**update-individual-pool-balance (pool-identifier new-balance)**
Updates the balance for a specific pool. Callable by owner or authorized agents.

## Events

All major operations emit events for monitoring and auditing:

- `pool-registered`: New pool added to system
- `rebalancing-executed`: Portfolio rebalancing completed
- `ai-recommendation-submitted`: Oracle submitted allocation advice
- `emergency-rebalancing-triggered`: Emergency rebalancing initiated
- `oracle-authorized/revoked`: Oracle permissions changed
- `agent-authorized/revoked`: Agent permissions changed
- `strategy-updated`: Active strategy changed
- `cooldown-updated`: Cooldown period modified
- `slippage-updated`: Slippage tolerance changed
- `rebalancing-paused/unpaused`: Operations paused or resumed
- `total-assets-updated`: Portfolio value updated
- `pool-balance-updated`: Individual pool balance updated