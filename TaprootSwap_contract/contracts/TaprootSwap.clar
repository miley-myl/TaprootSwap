;; title: TaprootSwap
;; version: 1.0.0
;; summary: AMM pool for synthetic Bitcoin bridging and specialized swaps
;; description: An automated market maker leveraging efficient swap mechanisms
;;              for synthetic BTC and other tokens on Stacks

;; traits
;;

;; token definitions
(define-fungible-token taproot-lp)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-POOL-NOT-INITIALIZED (err u101))
(define-constant ERR-POOL-ALREADY-INITIALIZED (err u102))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-SLIPPAGE-EXCEEDED (err u105))
(define-constant ERR-ZERO-AMOUNT (err u106))
(define-constant ERR-TRANSFER-FAILED (err u107))
(define-constant ERR-INVALID-POOL (err u108))
(define-constant ERR-SAME-TOKEN (err u109))
(define-constant ERR-DEADLINE-EXPIRED (err u110))

;; Fee constants (basis points - 1 bp = 0.01%)
(define-constant FEE-NUMERATOR u30) ;; 0.30% swap fee
(define-constant FEE-DENOMINATOR u10000)
(define-constant PROTOCOL-FEE-SHARE u5) ;; 5% of fees go to protocol

;; Precision for calculations
(define-constant PRECISION u1000000)

;; data vars
(define-data-var pool-count uint u0)
(define-data-var protocol-fee-recipient principal CONTRACT-OWNER)
(define-data-var paused bool false)

;; data maps

;; Pool information storage
(define-map pools
  uint
  {
    token-x: principal,
    token-y: principal,
    reserve-x: uint,
    reserve-y: uint,
    total-lp-supply: uint,
    fee-to-protocol: uint,
    block-height-last: uint
  }
)

;; Map token pair to pool ID for quick lookup
(define-map token-pair-to-pool
  { token-x: principal, token-y: principal }
  uint
)

;; LP token balances per pool per user
(define-map lp-balances
  { pool-id: uint, owner: principal }
  uint
)

;; Accumulated protocol fees per pool
(define-map protocol-fees
  uint
  { fee-x: uint, fee-y: uint }
)

;; public functions

;; Initialize a new liquidity pool
(define-public (create-pool
    (token-x principal)
    (token-y principal)
    (initial-x uint)
    (initial-y uint))
  (let
    (
      (pool-id (var-get pool-count))
      (sorted-tokens (sort-tokens token-x token-y))
      (sorted-x (get token-x sorted-tokens))
      (sorted-y (get token-y sorted-tokens))
      (sorted-initial-x (if (is-eq token-x sorted-x) initial-x initial-y))
      (sorted-initial-y (if (is-eq token-x sorted-x) initial-y initial-x))
    )
    ;; Validation
    (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-eq token-x token-y)) ERR-SAME-TOKEN)
    (asserts! (> initial-x u0) ERR-ZERO-AMOUNT)
    (asserts! (> initial-y u0) ERR-ZERO-AMOUNT)
    (asserts! (is-none (map-get? token-pair-to-pool { token-x: sorted-x, token-y: sorted-y })) ERR-POOL-ALREADY-INITIALIZED)

    ;; Calculate initial LP tokens (geometric mean)
    (let
      (
        (initial-lp (sqrti (* sorted-initial-x sorted-initial-y)))
      )
      ;; Create the pool
      (map-set pools pool-id {
        token-x: sorted-x,
        token-y: sorted-y,
        reserve-x: sorted-initial-x,
        reserve-y: sorted-initial-y,
        total-lp-supply: initial-lp,
        fee-to-protocol: u0,
        block-height-last: stacks-block-height
      })

      ;; Set up token pair mapping
      (map-set token-pair-to-pool { token-x: sorted-x, token-y: sorted-y } pool-id)

      ;; Initialize protocol fees
      (map-set protocol-fees pool-id { fee-x: u0, fee-y: u0 })

      ;; Mint LP tokens to creator
      (map-set lp-balances { pool-id: pool-id, owner: tx-sender } initial-lp)
      (try! (ft-mint? taproot-lp initial-lp tx-sender))

      ;; Increment pool counter
      (var-set pool-count (+ pool-id u1))

      (ok { pool-id: pool-id, lp-tokens: initial-lp })
    )
  )
)

;; Add liquidity to an existing pool
(define-public (add-liquidity
    (pool-id uint)
    (amount-x uint)
    (amount-y uint)
    (min-lp-tokens uint))
  (let
    (
      (pool (unwrap! (map-get? pools pool-id) ERR-POOL-NOT-INITIALIZED))
      (reserve-x (get reserve-x pool))
      (reserve-y (get reserve-y pool))
      (total-lp (get total-lp-supply pool))
    )
    ;; Validation
    (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
    (asserts! (> amount-x u0) ERR-ZERO-AMOUNT)
    (asserts! (> amount-y u0) ERR-ZERO-AMOUNT)

    ;; Calculate optimal amounts and LP tokens to mint
    (let
      (
        (lp-from-x (/ (* amount-x total-lp) reserve-x))
        (lp-from-y (/ (* amount-y total-lp) reserve-y))
        (lp-to-mint (if (<= lp-from-x lp-from-y) lp-from-x lp-from-y))
        (actual-x (/ (* lp-to-mint reserve-x) total-lp))
        (actual-y (/ (* lp-to-mint reserve-y) total-lp))
      )
      ;; Check slippage
      (asserts! (>= lp-to-mint min-lp-tokens) ERR-SLIPPAGE-EXCEEDED)

      ;; Update pool reserves
      (map-set pools pool-id (merge pool {
        reserve-x: (+ reserve-x actual-x),
        reserve-y: (+ reserve-y actual-y),
        total-lp-supply: (+ total-lp lp-to-mint),
        block-height-last: stacks-block-height
      }))

      ;; Update user's LP balance
      (let
        (
          (current-lp (default-to u0 (map-get? lp-balances { pool-id: pool-id, owner: tx-sender })))
        )
        (map-set lp-balances { pool-id: pool-id, owner: tx-sender } (+ current-lp lp-to-mint))
      )

      ;; Mint LP tokens
      (try! (ft-mint? taproot-lp lp-to-mint tx-sender))

      (ok { lp-tokens: lp-to-mint, amount-x: actual-x, amount-y: actual-y })
    )
  )
)

;; Remove liquidity from a pool
(define-public (remove-liquidity
    (pool-id uint)
    (lp-amount uint)
    (min-x uint)
    (min-y uint))
  (let
    (
      (pool (unwrap! (map-get? pools pool-id) ERR-POOL-NOT-INITIALIZED))
      (reserve-x (get reserve-x pool))
      (reserve-y (get reserve-y pool))
      (total-lp (get total-lp-supply pool))
      (user-lp (default-to u0 (map-get? lp-balances { pool-id: pool-id, owner: tx-sender })))
    )
    ;; Validation
    (asserts! (>= user-lp lp-amount) ERR-INSUFFICIENT-LIQUIDITY)
    (asserts! (> lp-amount u0) ERR-ZERO-AMOUNT)

    ;; Calculate amounts to return
    (let
      (
        (amount-x (/ (* lp-amount reserve-x) total-lp))
        (amount-y (/ (* lp-amount reserve-y) total-lp))
      )
      ;; Check slippage
      (asserts! (>= amount-x min-x) ERR-SLIPPAGE-EXCEEDED)
      (asserts! (>= amount-y min-y) ERR-SLIPPAGE-EXCEEDED)

      ;; Update pool reserves
      (map-set pools pool-id (merge pool {
        reserve-x: (- reserve-x amount-x),
        reserve-y: (- reserve-y amount-y),
        total-lp-supply: (- total-lp lp-amount),
        block-height-last: stacks-block-height
      }))

      ;; Update user's LP balance
      (map-set lp-balances { pool-id: pool-id, owner: tx-sender } (- user-lp lp-amount))

      ;; Burn LP tokens
      (try! (ft-burn? taproot-lp lp-amount tx-sender))

      (ok { amount-x: amount-x, amount-y: amount-y })
    )
  )
)

;; Swap token X for token Y
(define-public (swap-x-for-y
    (pool-id uint)
    (amount-in uint)
    (min-amount-out uint)
    (deadline uint))
  (let
    (
      (pool (unwrap! (map-get? pools pool-id) ERR-POOL-NOT-INITIALIZED))
      (reserve-x (get reserve-x pool))
      (reserve-y (get reserve-y pool))
    )
    ;; Validation
    (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
    (asserts! (<= stacks-block-height deadline) ERR-DEADLINE-EXPIRED)
    (asserts! (> amount-in u0) ERR-ZERO-AMOUNT)

    ;; Calculate output amount using constant product formula with fees
    (let
      (
        (amount-in-with-fee (* amount-in (- FEE-DENOMINATOR FEE-NUMERATOR)))
        (numerator (* amount-in-with-fee reserve-y))
        (denominator (+ (* reserve-x FEE-DENOMINATOR) amount-in-with-fee))
        (amount-out (/ numerator denominator))
        (protocol-fee (/ (* amount-in FEE-NUMERATOR PROTOCOL-FEE-SHARE) (* FEE-DENOMINATOR u100)))
      )
      ;; Check slippage
      (asserts! (>= amount-out min-amount-out) ERR-SLIPPAGE-EXCEEDED)
      (asserts! (< amount-out reserve-y) ERR-INSUFFICIENT-LIQUIDITY)

      ;; Update pool reserves
      (map-set pools pool-id (merge pool {
        reserve-x: (+ reserve-x amount-in),
        reserve-y: (- reserve-y amount-out),
        block-height-last: stacks-block-height
      }))

      ;; Update protocol fees
      (let
        (
          (current-fees (default-to { fee-x: u0, fee-y: u0 } (map-get? protocol-fees pool-id)))
        )
        (map-set protocol-fees pool-id {
          fee-x: (+ (get fee-x current-fees) protocol-fee),
          fee-y: (get fee-y current-fees)
        })
      )

      (ok { amount-in: amount-in, amount-out: amount-out })
    )
  )
)

;; Swap token Y for token X
(define-public (swap-y-for-x
    (pool-id uint)
    (amount-in uint)
    (min-amount-out uint)
    (deadline uint))
  (let
    (
      (pool (unwrap! (map-get? pools pool-id) ERR-POOL-NOT-INITIALIZED))
      (reserve-x (get reserve-x pool))
      (reserve-y (get reserve-y pool))
    )
    ;; Validation
    (asserts! (not (var-get paused)) ERR-NOT-AUTHORIZED)
    (asserts! (<= stacks-block-height deadline) ERR-DEADLINE-EXPIRED)
    (asserts! (> amount-in u0) ERR-ZERO-AMOUNT)

    ;; Calculate output amount using constant product formula with fees
    (let
      (
        (amount-in-with-fee (* amount-in (- FEE-DENOMINATOR FEE-NUMERATOR)))
        (numerator (* amount-in-with-fee reserve-x))
        (denominator (+ (* reserve-y FEE-DENOMINATOR) amount-in-with-fee))
        (amount-out (/ numerator denominator))
        (protocol-fee (/ (* amount-in FEE-NUMERATOR PROTOCOL-FEE-SHARE) (* FEE-DENOMINATOR u100)))
      )
      ;; Check slippage
      (asserts! (>= amount-out min-amount-out) ERR-SLIPPAGE-EXCEEDED)
      (asserts! (< amount-out reserve-x) ERR-INSUFFICIENT-LIQUIDITY)

      ;; Update pool reserves
      (map-set pools pool-id (merge pool {
        reserve-x: (- reserve-x amount-out),
        reserve-y: (+ reserve-y amount-in),
        block-height-last: stacks-block-height
      }))

      ;; Update protocol fees
      (let
        (
          (current-fees (default-to { fee-x: u0, fee-y: u0 } (map-get? protocol-fees pool-id)))
        )
        (map-set protocol-fees pool-id {
          fee-x: (get fee-x current-fees),
          fee-y: (+ (get fee-y current-fees) protocol-fee)
        })
      )

      (ok { amount-in: amount-in, amount-out: amount-out })
    )
  )
)

;; Collect accumulated protocol fees
(define-public (collect-protocol-fees (pool-id uint))
  (let
    (
      (fees (unwrap! (map-get? protocol-fees pool-id) ERR-POOL-NOT-INITIALIZED))
      (recipient (var-get protocol-fee-recipient))
    )
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)

    ;; Reset fees
    (map-set protocol-fees pool-id { fee-x: u0, fee-y: u0 })

    (ok fees)
  )
)

;; Admin: Set protocol fee recipient
(define-public (set-fee-recipient (new-recipient principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set protocol-fee-recipient new-recipient)
    (ok true)
  )
)

;; Admin: Pause/unpause contract
(define-public (set-paused (new-paused bool))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (var-set paused new-paused)
    (ok true)
  )
)

;; read only functions

;; Get pool information
(define-read-only (get-pool (pool-id uint))
  (map-get? pools pool-id)
)

;; Get pool ID for a token pair
(define-read-only (get-pool-id (token-x principal) (token-y principal))
  (let
    (
      (sorted (sort-tokens token-x token-y))
    )
    (map-get? token-pair-to-pool { token-x: (get token-x sorted), token-y: (get token-y sorted) })
  )
)

;; Get user's LP balance for a pool
(define-read-only (get-lp-balance (pool-id uint) (owner principal))
  (default-to u0 (map-get? lp-balances { pool-id: pool-id, owner: owner }))
)

;; Calculate expected output for a swap (X to Y)
(define-read-only (get-swap-x-to-y-quote (pool-id uint) (amount-in uint))
  (match (map-get? pools pool-id)
    pool
    (let
      (
        (reserve-x (get reserve-x pool))
        (reserve-y (get reserve-y pool))
        (amount-in-with-fee (* amount-in (- FEE-DENOMINATOR FEE-NUMERATOR)))
        (numerator (* amount-in-with-fee reserve-y))
        (denominator (+ (* reserve-x FEE-DENOMINATOR) amount-in-with-fee))
      )
      (ok (/ numerator denominator))
    )
    ERR-POOL-NOT-INITIALIZED
  )
)

;; Calculate expected output for a swap (Y to X)
(define-read-only (get-swap-y-to-x-quote (pool-id uint) (amount-in uint))
  (match (map-get? pools pool-id)
    pool
    (let
      (
        (reserve-x (get reserve-x pool))
        (reserve-y (get reserve-y pool))
        (amount-in-with-fee (* amount-in (- FEE-DENOMINATOR FEE-NUMERATOR)))
        (numerator (* amount-in-with-fee reserve-x))
        (denominator (+ (* reserve-y FEE-DENOMINATOR) amount-in-with-fee))
      )
      (ok (/ numerator denominator))
    )
    ERR-POOL-NOT-INITIALIZED
  )
)

;; Get total number of pools
(define-read-only (get-pool-count)
  (var-get pool-count)
)

;; Get accumulated protocol fees for a pool
(define-read-only (get-protocol-fees (pool-id uint))
  (map-get? protocol-fees pool-id)
)

;; Check if contract is paused
(define-read-only (is-paused)
  (var-get paused)
)

;; Calculate price impact for a swap
(define-read-only (get-price-impact (pool-id uint) (amount-in uint) (is-x-to-y bool))
  (match (map-get? pools pool-id)
    pool
    (let
      (
        (reserve-x (get reserve-x pool))
        (reserve-y (get reserve-y pool))
        (spot-price (if is-x-to-y
                      (/ (* reserve-y PRECISION) reserve-x)
                      (/ (* reserve-x PRECISION) reserve-y)))
        (amount-out (if is-x-to-y
                      (unwrap-panic (get-swap-x-to-y-quote pool-id amount-in))
                      (unwrap-panic (get-swap-y-to-x-quote pool-id amount-in))))
        (exec-price (/ (* amount-out PRECISION) amount-in))
      )
      (ok {
        spot-price: spot-price,
        execution-price: exec-price,
        impact: (if (> spot-price exec-price)
                  (/ (* (- spot-price exec-price) u10000) spot-price)
                  u0)
      })
    )
    ERR-POOL-NOT-INITIALIZED
  )
)

;; private functions

;; Sort tokens to ensure consistent ordering
(define-private (sort-tokens (token-a principal) (token-b principal))
  (if (< (principal-to-buff token-a) (principal-to-buff token-b))
    { token-x: token-a, token-y: token-b }
    { token-x: token-b, token-y: token-a }
  )
)

;; Convert principal to buffer for comparison
(define-private (principal-to-buff (p principal))
  (unwrap-panic (to-consensus-buff? p))
)

;; Note: sqrti is a built-in function in Clarity 2.0+, no custom implementation needed
