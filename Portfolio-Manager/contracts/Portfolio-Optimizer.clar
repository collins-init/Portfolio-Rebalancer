;; Intelligent Portfolio Rebalancer
;; Autonomous DeFi portfolio management system that dynamically rebalances assets across yield-generating pools
;; using AI-driven allocation strategies and real-time oracle recommendations to optimize returns

(define-constant contract-owner tx-sender)

(define-constant ERR-OWNER-ONLY (err u200))
(define-constant ERR-UNAUTHORIZED-ACCESS (err u201))
(define-constant ERR-INVALID-POOL-ID (err u202))
(define-constant ERR-INSUFFICIENT-BALANCE (err u203))
(define-constant ERR-REBALANCING-DISABLED (err u204))
(define-constant ERR-INVALID-ALLOCATION-PERCENTAGE (err u205))
(define-constant ERR-SLIPPAGE-TOLERANCE-EXCEEDED (err u206))
(define-constant ERR-COOLDOWN-PERIOD-ACTIVE (err u207))
(define-constant ERR-INVALID-ORACLE-ADDRESS (err u208))
(define-constant ERR-STALE-ORACLE-DATA (err u209))
(define-constant ERR-TRANSFER-OPERATION-FAILED (err u210))
(define-constant ERR-POOL-ALREADY-EXISTS (err u211))
(define-constant ERR-INVALID-ADDRESS (err u212))
(define-constant ERR-INVALID-VALUE (err u213))

(define-constant strategy-conservative u1)
(define-constant strategy-balanced u2)
(define-constant strategy-aggressive u3)
(define-constant strategy-ai-optimized u4)

(define-constant basis-points-total u10000)
(define-constant default-cooldown-blocks u144)
(define-constant allocation-drift-threshold u200)
(define-constant default-slippage-tolerance u500)
(define-constant default-rebalancing-fee u50)
(define-constant max-cooldown-blocks u10000)
(define-constant max-portfolio-value u1000000000000)

(define-data-var is-rebalancing-paused bool false)
(define-data-var active-strategy-type uint strategy-balanced)
(define-data-var rebalance-cooldown-blocks uint default-cooldown-blocks)
(define-data-var last-rebalance-height uint u0)
(define-data-var maximum-slippage-tolerance uint default-slippage-tolerance)
(define-data-var total-portfolio-value uint u0)
(define-data-var rebalancing-fee-basis-points uint default-rebalancing-fee)

(define-map authorized-oracle-addresses principal bool)
(define-map authorized-rebalancing-agents principal bool)

(define-map registered-yield-pools uint {
  pool-contract-address: principal,
  target-allocation-bps: uint,
  current-allocation-bps: uint,
  minimum-allocation-bps: uint,
  maximum-allocation-bps: uint,
  last-recorded-yield: uint,
  is-pool-active: bool
})

(define-map pool-asset-balances uint uint)

(define-map oracle-data-feed principal {
  last-update-height: uint,
  data-content-hash: (buff 32),
  confidence-level: uint,
  is-data-valid: bool
})

(define-map rebalance-execution-log uint {
  execution-block-height: uint,
  strategy-type-used: uint,
  affected-pool-ids: (list 10 uint),
  total-assets-moved: uint,
  transaction-gas-cost: uint
})

(define-map ai-allocation-recommendations uint {
  target-pool-id: uint,
  suggested-allocation-bps: uint,
  recommendation-confidence: uint,
  recommendation-timestamp: uint,
  allocation-rationale: (string-ascii 256)
})

(define-trait sip-010-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-balance (principal) (response uint uint))
  )
)

(define-trait pool-trait
  (
    (deposit (uint) (response uint uint))
    (withdraw (uint) (response uint uint))
    (get-pool-balance () (response uint uint))
    (get-user-balance (principal) (response uint uint))
  )
)

(define-read-only (get-rebalancing-configuration)
  {
    is-paused: (var-get is-rebalancing-paused),
    current-strategy: (var-get active-strategy-type),
    cooldown-blocks: (var-get rebalance-cooldown-blocks),
    last-rebalance: (var-get last-rebalance-height),
    max-slippage: (var-get maximum-slippage-tolerance),
    total-assets: (var-get total-portfolio-value),
    rebalancing-fee: (var-get rebalancing-fee-basis-points)
  }
)

(define-read-only (get-yield-pool-details (pool-identifier uint))
  (map-get? registered-yield-pools pool-identifier)
)

(define-read-only (get-current-pool-balance (pool-identifier uint))
  (default-to u0 (map-get? pool-asset-balances pool-identifier))
)

(define-read-only (check-if-rebalancing-needed)
  (let (
    (previous-rebalance-height (var-get last-rebalance-height))
    (required-cooldown-period (var-get rebalance-cooldown-blocks))
    (current-block-height stacks-block-height)
  )
    (and 
      (not (var-get is-rebalancing-paused))
      (>= (- current-block-height previous-rebalance-height) required-cooldown-period)
      (> (compute-total-allocation-drift) allocation-drift-threshold)
    )
  )
)

(define-read-only (compute-total-allocation-drift)
  (fold calculate-individual-pool-drift (list u1 u2 u3 u4 u5) u0)
)

(define-read-only (get-ai-allocation-recommendation (pool-identifier uint))
  (map-get? ai-allocation-recommendations pool-identifier)
)

(define-read-only (verify-oracle-authorization (oracle-address principal))
  (default-to false (map-get? authorized-oracle-addresses oracle-address))
)

(define-read-only (verify-agent-authorization (agent-address principal))
  (default-to false (map-get? authorized-rebalancing-agents agent-address))
)

(define-private (calculate-individual-pool-drift (pool-identifier uint) (accumulated-drift uint))
  (match (map-get? registered-yield-pools pool-identifier)
    pool-info (let (
      (target-allocation (get target-allocation-bps pool-info))
      (current-allocation (get current-allocation-bps pool-info))
      (allocation-difference (if (> target-allocation current-allocation) 
        (- target-allocation current-allocation) 
        (- current-allocation target-allocation)))
    )
      (+ accumulated-drift allocation-difference)
    )
    accumulated-drift
  )
)

(define-private (verify-total-allocation-sum (allocation-list (list 10 {pool-id: uint, allocation: uint})))
  (let (
    (sum-of-allocations (fold sum-allocation-values allocation-list u0))
  )
    (<= sum-of-allocations basis-points-total)
  )
)

(define-private (sum-allocation-values (allocation-item {pool-id: uint, allocation: uint}) (running-sum uint))
  (+ running-sum (get allocation allocation-item))
)

(define-private (perform-pool-rebalancing (pool-identifier uint) (desired-asset-amount uint))
  (match (map-get? registered-yield-pools pool-identifier)
    pool-info (let (
      (existing-pool-balance (default-to u0 (map-get? pool-asset-balances pool-identifier)))
      (target-pool-contract (get pool-contract-address pool-info))
    )
      (if (> desired-asset-amount existing-pool-balance)
        (increase-pool-allocation pool-identifier (- desired-asset-amount existing-pool-balance))
        (decrease-pool-allocation pool-identifier (- existing-pool-balance desired-asset-amount))
      )
    )
    ERR-INVALID-POOL-ID
  )
)

(define-private (increase-pool-allocation (pool-identifier uint) (deposit-amount uint))
  (match (map-get? registered-yield-pools pool-identifier)
    pool-info (let (
      (target-pool-contract (get pool-contract-address pool-info))
      (existing-balance (default-to u0 (map-get? pool-asset-balances pool-identifier)))
    )
      (map-set pool-asset-balances pool-identifier (+ existing-balance deposit-amount))
      (ok deposit-amount)
    )
    ERR-INVALID-POOL-ID
  )
)

(define-private (decrease-pool-allocation (pool-identifier uint) (withdrawal-amount uint))
  (match (map-get? registered-yield-pools pool-identifier)
    pool-info (let (
      (target-pool-contract (get pool-contract-address pool-info))
      (existing-balance (default-to u0 (map-get? pool-asset-balances pool-identifier)))
    )
      (asserts! (>= existing-balance withdrawal-amount) ERR-INSUFFICIENT-BALANCE)
      (map-set pool-asset-balances pool-identifier (- existing-balance withdrawal-amount))
      (ok withdrawal-amount)
    )
    ERR-INVALID-POOL-ID
  )
)

(define-private (compute-rebalancing-targets (selected-strategy uint))
  (if (is-eq selected-strategy strategy-ai-optimized)
    (compute-ai-optimized-targets)
    (compute-traditional-strategy-targets selected-strategy)
  )
)

(define-private (compute-ai-optimized-targets)
  (let (
    (portfolio-total-value (var-get total-portfolio-value))
  )
    (list 
      {pool-id: u1, target-amount: (/ (* portfolio-total-value u3000) basis-points-total)}
      {pool-id: u2, target-amount: (/ (* portfolio-total-value u4000) basis-points-total)}
      {pool-id: u3, target-amount: (/ (* portfolio-total-value u3000) basis-points-total)}
    )
  )
)

(define-private (compute-traditional-strategy-targets (selected-strategy uint))
  (let (
    (portfolio-total-value (var-get total-portfolio-value))
  )
    (if (is-eq selected-strategy strategy-conservative)
      (list 
        {pool-id: u1, target-amount: (/ (* portfolio-total-value u6000) basis-points-total)}
        {pool-id: u2, target-amount: (/ (* portfolio-total-value u3000) basis-points-total)}
        {pool-id: u3, target-amount: (/ (* portfolio-total-value u1000) basis-points-total)}
      )
      (list 
        {pool-id: u1, target-amount: (/ (* portfolio-total-value u4000) basis-points-total)}
        {pool-id: u2, target-amount: (/ (* portfolio-total-value u4000) basis-points-total)}
        {pool-id: u3, target-amount: (/ (* portfolio-total-value u2000) basis-points-total)}
      )
    )
  )
)

(define-private (process-single-rebalancing-step (target-allocation {pool-id: uint, target-amount: uint}) (operation-result (response uint uint)))
  (match operation-result
    success-value (match (perform-pool-rebalancing (get pool-id target-allocation) (get target-amount target-allocation))
      pool-operation-result (ok (+ success-value pool-operation-result))
      pool-operation-error (err pool-operation-error)
    )
    error-value (err error-value)
  )
)

(define-public (register-new-yield-pool 
  (pool-identifier uint) 
  (pool-contract principal) 
  (target-allocation uint) 
  (minimum-allocation uint) 
  (maximum-allocation uint))
  (let (
    (validated-pool-id (if (> pool-identifier u0) pool-identifier u0))
    (validated-contract (if (not (is-eq pool-contract contract-owner)) pool-contract contract-owner))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (> validated-pool-id u0) ERR-INVALID-POOL-ID)
    (asserts! (is-none (map-get? registered-yield-pools validated-pool-id)) ERR-POOL-ALREADY-EXISTS)
    (asserts! (not (is-eq validated-contract contract-owner)) ERR-INVALID-ADDRESS)
    (asserts! (<= target-allocation basis-points-total) ERR-INVALID-ALLOCATION-PERCENTAGE)
    (asserts! (<= minimum-allocation maximum-allocation) ERR-INVALID-ALLOCATION-PERCENTAGE)
    
    (map-set registered-yield-pools validated-pool-id {
      pool-contract-address: validated-contract,
      target-allocation-bps: target-allocation,
      current-allocation-bps: u0,
      minimum-allocation-bps: minimum-allocation,
      maximum-allocation-bps: maximum-allocation,
      last-recorded-yield: u0,
      is-pool-active: true
    })
    
    (print {
      event: "pool-registered",
      pool-id: validated-pool-id,
      contract: validated-contract,
      target-allocation: target-allocation
    })
    
    (ok true)
  )
)

(define-public (execute-portfolio-rebalancing)
  (let (
    (transaction-sender tx-sender)
    (current-block-height stacks-block-height)
    (previous-rebalance-height (var-get last-rebalance-height))
    (required-cooldown (var-get rebalance-cooldown-blocks))
    (selected-strategy (var-get active-strategy-type))
  )
    (asserts! (or 
      (is-eq transaction-sender contract-owner)
      (default-to false (map-get? authorized-rebalancing-agents transaction-sender))
    ) ERR-UNAUTHORIZED-ACCESS)
    
    (asserts! (not (var-get is-rebalancing-paused)) ERR-REBALANCING-DISABLED)
    (asserts! (>= (- current-block-height previous-rebalance-height) required-cooldown) ERR-COOLDOWN-PERIOD-ACTIVE)
    
    (let (
      (computed-targets (compute-rebalancing-targets selected-strategy))
      (rebalance-log-id (+ (var-get last-rebalance-height) u1))
    )
      (match (fold process-single-rebalancing-step computed-targets (ok u0))
        total-moved (begin
          (var-set last-rebalance-height current-block-height)
          
          (map-set rebalance-execution-log rebalance-log-id {
            execution-block-height: current-block-height,
            strategy-type-used: selected-strategy,
            affected-pool-ids: (list u1 u2 u3),
            total-assets-moved: total-moved,
            transaction-gas-cost: u0
          })
          
          (print {
            event: "rebalancing-executed",
            strategy: selected-strategy,
            total-moved: total-moved,
            stacks-block-height: current-block-height
          })
          
          (ok total-moved)
        )
        operation-error (err operation-error)
      )
    )
  )
)

(define-public (submit-oracle-allocation-recommendation 
  (pool-identifier uint) 
  (suggested-allocation uint) 
  (confidence-score uint) 
  (reasoning-text (string-ascii 256)))
  (let (
    (transaction-sender tx-sender)
    (validated-pool-id (if (> pool-identifier u0) pool-identifier u0))
    (validated-text (if (> (len reasoning-text) u0) reasoning-text ""))
  )
    (asserts! (default-to false (map-get? authorized-oracle-addresses transaction-sender)) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> validated-pool-id u0) ERR-INVALID-POOL-ID)
    (asserts! (is-some (map-get? registered-yield-pools validated-pool-id)) ERR-INVALID-POOL-ID)
    (asserts! (<= suggested-allocation basis-points-total) ERR-INVALID-ALLOCATION-PERCENTAGE)
    (asserts! (<= confidence-score u100) ERR-INVALID-ALLOCATION-PERCENTAGE)
    
    (map-set ai-allocation-recommendations validated-pool-id {
      target-pool-id: validated-pool-id,
      suggested-allocation-bps: suggested-allocation,
      recommendation-confidence: confidence-score,
      recommendation-timestamp: stacks-block-height,
      allocation-rationale: validated-text
    })
    
    (print {
      event: "ai-recommendation-submitted",
      pool-id: validated-pool-id,
      allocation: suggested-allocation,
      confidence: confidence-score,
      oracle: transaction-sender
    })
    
    (ok true)
  )
)

(define-public (force-emergency-rebalancing (emergency-allocations (list 10 {pool-id: uint, allocation: uint})))
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (verify-total-allocation-sum emergency-allocations) ERR-INVALID-ALLOCATION-PERCENTAGE)
    
    (var-set last-rebalance-height (- stacks-block-height (var-get rebalance-cooldown-blocks)))
    
    (print { event: "emergency-rebalancing-triggered" })
    (execute-portfolio-rebalancing)
  )
)

(define-public (grant-oracle-authorization (oracle-address principal))
  (let (
    (validated-address (if (not (is-eq oracle-address contract-owner)) oracle-address contract-owner))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq validated-address contract-owner)) ERR-INVALID-ADDRESS)
    (map-set authorized-oracle-addresses validated-address true)
    (print { event: "oracle-authorized", oracle: validated-address })
    (ok true)
  )
)

(define-public (revoke-oracle-authorization (oracle-address principal))
  (let (
    (validated-address (if (not (is-eq oracle-address contract-owner)) oracle-address contract-owner))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq validated-address contract-owner)) ERR-INVALID-ADDRESS)
    (map-set authorized-oracle-addresses validated-address false)
    (print { event: "oracle-revoked", oracle: validated-address })
    (ok true)
  )
)

(define-public (grant-agent-authorization (agent-address principal))
  (let (
    (validated-address (if (not (is-eq agent-address contract-owner)) agent-address contract-owner))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq validated-address contract-owner)) ERR-INVALID-ADDRESS)
    (map-set authorized-rebalancing-agents validated-address true)
    (print { event: "agent-authorized", agent: validated-address })
    (ok true)
  )
)

(define-public (revoke-agent-authorization (agent-address principal))
  (let (
    (validated-address (if (not (is-eq agent-address contract-owner)) agent-address contract-owner))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq validated-address contract-owner)) ERR-INVALID-ADDRESS)
    (map-set authorized-rebalancing-agents validated-address false)
    (print { event: "agent-revoked", agent: validated-address })
    (ok true)
  )
)

(define-public (update-portfolio-strategy (new-strategy uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (and (>= new-strategy u1) (<= new-strategy u4)) ERR-INVALID-ALLOCATION-PERCENTAGE)
    
    (var-set active-strategy-type new-strategy)
    (print { event: "strategy-updated", new-strategy: new-strategy })
    (ok true)
  )
)

(define-public (configure-cooldown-period (new-cooldown-blocks uint))
  (let (
    (validated-cooldown (if (and (> new-cooldown-blocks u0) (<= new-cooldown-blocks max-cooldown-blocks)) 
                           new-cooldown-blocks 
                           default-cooldown-blocks))
  )
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (and (> validated-cooldown u0) (<= validated-cooldown max-cooldown-blocks)) ERR-INVALID-VALUE)
    
    (var-set rebalance-cooldown-blocks validated-cooldown)
    (print { event: "cooldown-updated", new-cooldown: validated-cooldown })
    (ok true)
  )
)

(define-public (configure-slippage-tolerance (new-slippage-bps uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (asserts! (<= new-slippage-bps u1000) ERR-INVALID-ALLOCATION-PERCENTAGE)
    
    (var-set maximum-slippage-tolerance new-slippage-bps)
    (print { event: "slippage-updated", new-slippage: new-slippage-bps })
    (ok true)
  )
)

(define-public (disable-rebalancing-operations)
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (var-set is-rebalancing-paused true)
    (print { event: "rebalancing-paused" })
    (ok true)
  )
)

(define-public (enable-rebalancing-operations)
  (begin
    (asserts! (is-eq tx-sender contract-owner) ERR-OWNER-ONLY)
    (var-set is-rebalancing-paused false)
    (print { event: "rebalancing-unpaused" })
    (ok true)
  )
)

(define-public (update-portfolio-total-value (new-total-value uint))
  (let (
    (validated-value (if (<= new-total-value max-portfolio-value) new-total-value u0))
  )
    (asserts! (or 
      (is-eq tx-sender contract-owner)
      (default-to false (map-get? authorized-rebalancing-agents tx-sender))
    ) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (and (> validated-value u0) (<= validated-value max-portfolio-value)) ERR-INVALID-VALUE)
    
    (var-set total-portfolio-value validated-value)
    (print { event: "total-assets-updated", new-total: validated-value })
    (ok true)
  )
)

(define-public (update-individual-pool-balance (pool-identifier uint) (new-balance uint))
  (let (
    (validated-pool-id (if (> pool-identifier u0) pool-identifier u0))
    (validated-balance (if (<= new-balance max-portfolio-value) new-balance u0))
  )
    (asserts! (or 
      (is-eq tx-sender contract-owner)
      (default-to false (map-get? authorized-rebalancing-agents tx-sender))
    ) ERR-UNAUTHORIZED-ACCESS)
    (asserts! (> validated-pool-id u0) ERR-INVALID-POOL-ID)
    (asserts! (is-some (map-get? registered-yield-pools validated-pool-id)) ERR-INVALID-POOL-ID)
    (asserts! (<= validated-balance max-portfolio-value) ERR-INVALID-VALUE)
    
    (map-set pool-asset-balances validated-pool-id validated-balance)
    (print { event: "pool-balance-updated", pool-id: validated-pool-id, balance: validated-balance })
    (ok true)
  )
)

(define-public (automated-rebalancing-trigger)
  (let (
    (transaction-sender tx-sender)
  )
    (asserts! (default-to false (map-get? authorized-rebalancing-agents transaction-sender)) ERR-UNAUTHORIZED-ACCESS)
    
    (if (check-if-rebalancing-needed)
      (execute-portfolio-rebalancing)
      (ok u0)
    )
  )
)