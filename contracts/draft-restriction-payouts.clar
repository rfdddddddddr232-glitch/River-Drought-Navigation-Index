;; Draft Restriction Payouts Contract
;; Automated payouts when stage thresholds are breached for N consecutive days
;;
;; This contract handles parametric insurance policies for river navigation disruptions,
;; automatically triggering payouts based on stage threshold breaches.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u300))
(define-constant err-unauthorized (err u301))
(define-constant err-policy-not-found (err u302))
(define-constant err-policy-exists (err u303))
(define-constant err-invalid-parameters (err u304))
(define-constant err-insufficient-funds (err u305))
(define-constant err-policy-expired (err u306))
(define-constant err-policy-inactive (err u307))
(define-constant err-claim-already-paid (err u308))
(define-constant err-threshold-not-met (err u309))

;; Policy status codes
(define-constant status-active u1)
(define-constant status-expired u2)
(define-constant status-claimed u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var total-policies uint u0)
(define-data-var total-payouts uint u0)
(define-data-var contract-balance uint u0)
(define-data-var min-consecutive-days uint u3)
(define-data-var max-consecutive-days uint u30)

;; Data Maps

;; Insurance policies
(define-map policies
  uint ;; policy-id
  {
    policy-id: uint,
    holder: principal,
    gauge-id: uint,
    stage-threshold: uint,      ;; stage height threshold in cm
    consecutive-days: uint,     ;; required consecutive days below threshold
    coverage-amount: uint,      ;; maximum payout in microSTX
    premium-paid: uint,         ;; premium amount paid
    start-block: uint,
    end-block: uint,
    status: uint,
    created-at: uint
  }
)

;; Track consecutive days below threshold
(define-map breach-tracking
  uint ;; policy-id
  {
    current-streak: uint,
    longest-streak: uint,
    last-check-block: uint,
    last-stage-reading: uint,
    breach-start-block: uint
  }
)

;; Payout tiers based on severity
(define-map payout-tiers
  uint ;; tier-level (1-4)
  {
    tier: uint,
    min-days: uint,
    max-days: uint,
    payout-percentage: uint  ;; percentage of coverage amount (0-100)
  }
)

;; Claims history
(define-map claims
  uint ;; claim-id
  {
    claim-id: uint,
    policy-id: uint,
    payout-amount: uint,
    breach-days: uint,
    claimed-at: uint,
    paid-to: principal
  }
)

;; Track claims count
(define-data-var total-claims uint u0)

;; Policy holder index
(define-map holder-policies
  { holder: principal, index: uint }
  uint  ;; policy-id
)

(define-map holder-policy-counts principal uint)

;; Private Functions

(define-private (calculate-payout (coverage-amount uint) (breach-days uint) (required-days uint))
  (let
    (
      (excess-days (if (> breach-days required-days) (- breach-days required-days) u0))
      (base-payout (/ (* coverage-amount u60) u100))  ;; 60% base
      (bonus-payout (/ (* coverage-amount excess-days u5) u100))  ;; 5% per excess day
      (total (+ base-payout bonus-payout))
    )
    (if (> total coverage-amount)
      coverage-amount
      total
    )
  )
)

(define-private (is-policy-active (policy-id uint))
  (match (map-get? policies policy-id)
    policy
      (and 
        (is-eq (get status policy) status-active)
        (>= stacks-block-height (get start-block policy))
        (<= stacks-block-height (get end-block policy))
      )
    false
  )
)

;; Initialize payout tiers
(map-set payout-tiers u1 { tier: u1, min-days: u3, max-days: u7, payout-percentage: u40 })
(map-set payout-tiers u2 { tier: u2, min-days: u8, max-days: u14, payout-percentage: u60 })
(map-set payout-tiers u3 { tier: u3, min-days: u15, max-days: u21, payout-percentage: u80 })
(map-set payout-tiers u4 { tier: u4, min-days: u22, max-days: u999, payout-percentage: u100 })

;; Public Functions

;; Create a new insurance policy
(define-public (create-policy
  (gauge-id uint)
  (stage-threshold uint)
  (consecutive-days uint)
  (coverage-amount uint)
  (duration-blocks uint)
)
  (let
    (
      (new-policy-id (+ (var-get total-policies) u1))
      (premium (/ coverage-amount u10))  ;; 10% of coverage as premium
      (holder-count (default-to u0 (map-get? holder-policy-counts tx-sender)))
    )
    (asserts! (>= consecutive-days (var-get min-consecutive-days)) err-invalid-parameters)
    (asserts! (<= consecutive-days (var-get max-consecutive-days)) err-invalid-parameters)
    (asserts! (> coverage-amount u0) err-invalid-parameters)
    (asserts! (> duration-blocks u0) err-invalid-parameters)
    
    ;; Create policy
    (map-set policies new-policy-id {
      policy-id: new-policy-id,
      holder: tx-sender,
      gauge-id: gauge-id,
      stage-threshold: stage-threshold,
      consecutive-days: consecutive-days,
      coverage-amount: coverage-amount,
      premium-paid: premium,
      start-block: stacks-block-height,
      end-block: (+ stacks-block-height duration-blocks),
      status: status-active,
      created-at: stacks-block-height
    })
    
    ;; Initialize breach tracking
    (map-set breach-tracking new-policy-id {
      current-streak: u0,
      longest-streak: u0,
      last-check-block: stacks-block-height,
      last-stage-reading: u0,
      breach-start-block: u0
    })
    
    ;; Update holder index
    (map-set holder-policies { holder: tx-sender, index: holder-count } new-policy-id)
    (map-set holder-policy-counts tx-sender (+ holder-count u1))
    
    ;; Update contract state
    (var-set total-policies new-policy-id)
    (var-set contract-balance (+ (var-get contract-balance) premium))
    
    (ok new-policy-id)
  )
)

;; Update breach tracking for a policy
(define-public (update-breach-tracking (policy-id uint) (current-stage uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
      (tracking (unwrap! (map-get? breach-tracking policy-id) err-policy-not-found))
      (is-breach (< current-stage (get stage-threshold policy)))
      (new-streak (if is-breach (+ (get current-streak tracking) u1) u0))
      (new-longest (if (> new-streak (get longest-streak tracking)) 
                      new-streak 
                      (get longest-streak tracking)))
    )
    (asserts! (is-policy-active policy-id) err-policy-inactive)
    
    (map-set breach-tracking policy-id {
      current-streak: new-streak,
      longest-streak: new-longest,
      last-check-block: stacks-block-height,
      last-stage-reading: current-stage,
      breach-start-block: (if (and is-breach (is-eq (get current-streak tracking) u0))
                            stacks-block-height
                            (get breach-start-block tracking))
    })
    
    (ok { 
      is-breach: is-breach, 
      streak: new-streak,
      threshold-met: (>= new-streak (get consecutive-days policy))
    })
  )
)

;; Process claim and payout
(define-public (process-claim (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
      (tracking (unwrap! (map-get? breach-tracking policy-id) err-policy-not-found))
      (breach-days (get longest-streak tracking))
      (required-days (get consecutive-days policy))
      (new-claim-id (+ (var-get total-claims) u1))
      (payout-amount (calculate-payout 
                      (get coverage-amount policy)
                      breach-days
                      required-days))
    )
    (asserts! (is-eq tx-sender (get holder policy)) err-unauthorized)
    (asserts! (is-eq (get status policy) status-active) err-policy-inactive)
    (asserts! (>= breach-days required-days) err-threshold-not-met)
    (asserts! (>= (var-get contract-balance) payout-amount) err-insufficient-funds)
    
    ;; Record claim
    (map-set claims new-claim-id {
      claim-id: new-claim-id,
      policy-id: policy-id,
      payout-amount: payout-amount,
      breach-days: breach-days,
      claimed-at: stacks-block-height,
      paid-to: tx-sender
    })
    
    ;; Update policy status
    (map-set policies policy-id (merge policy { status: status-claimed }))
    
    ;; Update contract state
    (var-set total-claims new-claim-id)
    (var-set total-payouts (+ (var-get total-payouts) payout-amount))
    (var-set contract-balance (- (var-get contract-balance) payout-amount))
    
    (ok {
      claim-id: new-claim-id,
      payout-amount: payout-amount,
      breach-days: breach-days
    })
  )
)

;; Cancel policy (before expiration)
(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (map-get? policies policy-id) err-policy-not-found))
    )
    (asserts! (is-eq tx-sender (get holder policy)) err-unauthorized)
    (asserts! (is-eq (get status policy) status-active) err-policy-inactive)
    
    (ok (map-set policies policy-id (merge policy { status: status-cancelled })))
  )
)

;; Admin: Add funds to contract
(define-public (add-funds (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-balance (+ (var-get contract-balance) amount))
    (ok true)
  )
)

;; Admin: Update consecutive days limits
(define-public (set-consecutive-days-limits (min-days uint) (max-days uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (< min-days max-days) err-invalid-parameters)
    (var-set min-consecutive-days min-days)
    (var-set max-consecutive-days max-days)
    (ok true)
  )
)

;; Read-only Functions

;; Get policy details
(define-read-only (get-policy (policy-id uint))
  (map-get? policies policy-id)
)

;; Get breach tracking
(define-read-only (get-breach-tracking (policy-id uint))
  (map-get? breach-tracking policy-id)
)

;; Get claim details
(define-read-only (get-claim (claim-id uint))
  (map-get? claims claim-id)
)

;; Get payout tier
(define-read-only (get-payout-tier (tier uint))
  (map-get? payout-tiers tier)
)

;; Get policy by holder and index
(define-read-only (get-holder-policy (holder principal) (index uint))
  (map-get? holder-policies { holder: holder, index: index })
)

;; Get holder policy count
(define-read-only (get-holder-policy-count (holder principal))
  (ok (default-to u0 (map-get? holder-policy-counts holder)))
)

;; Get total policies
(define-read-only (get-total-policies)
  (ok (var-get total-policies))
)

;; Get total claims
(define-read-only (get-total-claims)
  (ok (var-get total-claims))
)

;; Get contract balance
(define-read-only (get-contract-balance)
  (ok (var-get contract-balance))
)

;; Get total payouts
(define-read-only (get-total-payouts)
  (ok (var-get total-payouts))
)

;; Check if policy is claimable
(define-read-only (is-claimable (policy-id uint))
  (match (map-get? policies policy-id)
    policy
      (match (map-get? breach-tracking policy-id)
        tracking
          (ok (and
            (is-eq (get status policy) status-active)
            (>= (get longest-streak tracking) (get consecutive-days policy))
          ))
        (ok false)
      )
    (ok false)
  )
)

;; Calculate potential payout
(define-read-only (calculate-potential-payout (policy-id uint))
  (match (map-get? policies policy-id)
    policy
      (match (map-get? breach-tracking policy-id)
        tracking
          (ok (calculate-payout 
            (get coverage-amount policy)
            (get longest-streak tracking)
            (get consecutive-days policy)
          ))
        err-policy-not-found
      )
    err-policy-not-found
  )
)

;; Get policy summary
(define-read-only (get-policy-summary (policy-id uint))
  (match (map-get? policies policy-id)
    policy
      (match (map-get? breach-tracking policy-id)
        tracking
          (ok {
            holder: (get holder policy),
            coverage: (get coverage-amount policy),
            threshold: (get stage-threshold policy),
            required-days: (get consecutive-days policy),
            current-streak: (get current-streak tracking),
            longest-streak: (get longest-streak tracking),
            is-active: (is-policy-active policy-id),
            is-claimable: (>= (get longest-streak tracking) (get consecutive-days policy))
          })
        err-policy-not-found
      )
    err-policy-not-found
  )
)

;; title: draft-restriction-payouts
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

