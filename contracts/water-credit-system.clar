;; WaterX - Decentralized Water Credit System
;; A comprehensive smart contract for managing shared water resource usage through credits

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-insufficient-credits (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-account-suspended (err u106))
(define-constant err-trade-not-found (err u107))
(define-constant err-invalid-price (err u108))
(define-constant err-self-trade (err u109))
(define-constant err-trade-expired (err u110))

;; Data Variables
(define-data-var base-credit-allocation uint u1000000) ;; 1000 credits (micro-credits)
(define-data-var tier-one-threshold uint u500000)
(define-data-var tier-two-threshold uint u800000)
(define-data-var tier-one-rate uint u100) ;; 1.0x multiplier
(define-data-var tier-two-rate uint u150) ;; 1.5x multiplier
(define-data-var tier-three-rate uint u200) ;; 2.0x multiplier
(define-data-var total-credits-issued uint u0)
(define-data-var total-credits-consumed uint u0)
(define-data-var total-users-count uint u0)
(define-data-var trade-counter uint u0)
(define-data-var conservation-pool uint u0)

;; User status enumeration
(define-constant status-active u1)
(define-constant status-suspended u2)
(define-constant status-terminated u3)

;; Role enumeration
(define-constant role-admin u1)
(define-constant role-user u2)
(define-constant role-inspector u3)

;; Data Maps
(define-map users
    principal
    {
        registered-at: uint,
        credit-balance: uint,
        total-consumed: uint,
        status: uint,
        role: uint,
        last-refresh: uint,
        conservation-score: uint
    }
)

(define-map consumption-history
    { user: principal, consumption-id: uint }
    {
        amount: uint,
        timestamp: uint,
        meter-reading: uint,
        rate-applied: uint
    }
)

(define-map user-consumption-count
    principal
    uint
)

(define-map trade-orders
    uint
    {
        seller: principal,
        credits-amount: uint,
        price-per-credit: uint,
        active: bool,
        created-at: uint,
        expires-at: uint
    }
)

(define-map user-trade-history
    { user: principal, trade-id: uint }
    {
        counterparty: principal,
        amount: uint,
        total-price: uint,
        timestamp: uint,
        is-buyer: bool
    }
)

(define-map user-trade-count
    principal
    uint
)

;; Private Functions

(define-private (is-admin (user principal))
    (match (map-get? users user)
        user-data (is-eq (get role user-data) role-admin)
        false
    )
)

(define-private (is-account-active (user principal))
    (match (map-get? users user)
        user-data (is-eq (get status user-data) status-active)
        false
    )
)

(define-private (calculate-consumption-rate (user principal))
    (let
        (
            (user-data (unwrap! (map-get? users user) u100))
            (total-consumed (get total-consumed user-data))
        )
        (if (< total-consumed (var-get tier-one-threshold))
            (var-get tier-one-rate)
            (if (< total-consumed (var-get tier-two-threshold))
                (var-get tier-two-rate)
                (var-get tier-three-rate)
            )
        )
    )
)

;; Public Functions - Administrative

(define-public (initialize-system)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (map-set users contract-owner {
            registered-at: stacks-block-height,
            credit-balance: u0,
            total-consumed: u0,
            status: status-active,
            role: role-admin,
            last-refresh: stacks-block-height,
            conservation-score: u100
        })
        (var-set total-users-count u1)
        (ok true)
    )
)

(define-public (register-user (user principal) (initial-credits uint) (user-role uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (is-none (map-get? users user)) err-already-exists)
        (asserts! (> initial-credits u0) err-invalid-amount)
        
        (map-set users user {
            registered-at: stacks-block-height,
            credit-balance: initial-credits,
            total-consumed: u0,
            status: status-active,
            role: user-role,
            last-refresh: stacks-block-height,
            conservation-score: u100
        })
        
        (var-set total-credits-issued (+ (var-get total-credits-issued) initial-credits))
        (var-set total-users-count (+ (var-get total-users-count) u1))
        (ok true)
    )
)

(define-public (allocate-credits (user principal) (amount uint))
    (let
        (
            (user-data (unwrap! (map-get? users user) err-not-found))
            (new-balance (+ (get credit-balance user-data) amount))
        )
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (> amount u0) err-invalid-amount)
        
        (map-set users user (merge user-data { credit-balance: new-balance }))
        (var-set total-credits-issued (+ (var-get total-credits-issued) amount))
        (ok new-balance)
    )
)

(define-public (suspend-user (user principal))
    (let
        (
            (user-data (unwrap! (map-get? users user) err-not-found))
        )
        (asserts! (is-admin tx-sender) err-unauthorized)
        (map-set users user (merge user-data { status: status-suspended }))
        (ok true)
    )
)

(define-public (restore-user (user principal))
    (let
        (
            (user-data (unwrap! (map-get? users user) err-not-found))
        )
        (asserts! (is-admin tx-sender) err-unauthorized)
        (map-set users user (merge user-data { status: status-active }))
        (ok true)
    )
)

(define-public (update-tier-thresholds (tier-one uint) (tier-two uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (asserts! (< tier-one tier-two) err-invalid-amount)
        (var-set tier-one-threshold tier-one)
        (var-set tier-two-threshold tier-two)
        (ok true)
    )
)

(define-public (update-tier-rates (rate-one uint) (rate-two uint) (rate-three uint))
    (begin
        (asserts! (is-admin tx-sender) err-unauthorized)
        (var-set tier-one-rate rate-one)
        (var-set tier-two-rate rate-two)
        (var-set tier-three-rate rate-three)
        (ok true)
    )
)

;; Public Functions - User Operations

(define-public (consume-water (amount uint) (meter-reading uint))
    (let
        (
            (user-data (unwrap! (map-get? users tx-sender) err-not-found))
            (consumption-rate (calculate-consumption-rate tx-sender))
            (adjusted-cost (/ (* amount consumption-rate) u100))
            (current-balance (get credit-balance user-data))
            (consumption-count (default-to u0 (map-get? user-consumption-count tx-sender)))
        )
        (asserts! (is-account-active tx-sender) err-account-suspended)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= current-balance adjusted-cost) err-insufficient-credits)
        
        ;; Update user data
        (map-set users tx-sender (merge user-data {
            credit-balance: (- current-balance adjusted-cost),
            total-consumed: (+ (get total-consumed user-data) amount)
        }))
        
        ;; Record consumption
        (map-set consumption-history 
            { user: tx-sender, consumption-id: consumption-count }
            {
                amount: amount,
                timestamp: stacks-block-height,
                meter-reading: meter-reading,
                rate-applied: consumption-rate
            }
        )
        
        (map-set user-consumption-count tx-sender (+ consumption-count u1))
        (var-set total-credits-consumed (+ (var-get total-credits-consumed) adjusted-cost))
        
        (ok adjusted-cost)
    )
)

(define-public (create-trade-order (credits-amount uint) (price-per-credit uint) (duration uint))
    (let
        (
            (user-data (unwrap! (map-get? users tx-sender) err-not-found))
            (current-balance (get credit-balance user-data))
            (trade-id (var-get trade-counter))
        )
        (asserts! (is-account-active tx-sender) err-account-suspended)
        (asserts! (> credits-amount u0) err-invalid-amount)
        (asserts! (> price-per-credit u0) err-invalid-price)
        (asserts! (>= current-balance credits-amount) err-insufficient-credits)
        
        ;; Deduct credits from seller
        (map-set users tx-sender (merge user-data {
            credit-balance: (- current-balance credits-amount)
        }))
        
        ;; Create trade order
        (map-set trade-orders trade-id {
            seller: tx-sender,
            credits-amount: credits-amount,
            price-per-credit: price-per-credit,
            active: true,
            created-at: stacks-block-height,
            expires-at: (+ stacks-block-height duration)
        })
        
        (var-set trade-counter (+ trade-id u1))
        (ok trade-id)
    )
)

(define-public (purchase-credits (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trade-orders trade-id) err-trade-not-found))
            (seller (get seller trade))
            (credits-amount (get credits-amount trade))
            (price-per-credit (get price-per-credit trade))
            (total-cost (* credits-amount price-per-credit))
            (buyer-data (unwrap! (map-get? users tx-sender) err-not-found))
            (seller-data (unwrap! (map-get? users seller) err-not-found))
            (buyer-trade-count (default-to u0 (map-get? user-trade-count tx-sender)))
            (seller-trade-count (default-to u0 (map-get? user-trade-count seller)))
        )
        (asserts! (is-account-active tx-sender) err-account-suspended)
        (asserts! (get active trade) err-trade-not-found)
        (asserts! (not (is-eq tx-sender seller)) err-self-trade)
        (asserts! (<= stacks-block-height (get expires-at trade)) err-trade-expired)
        
        ;; Update buyer balance
        (map-set users tx-sender (merge buyer-data {
            credit-balance: (+ (get credit-balance buyer-data) credits-amount)
        }))
        
        ;; Record trade for buyer
        (map-set user-trade-history
            { user: tx-sender, trade-id: buyer-trade-count }
            {
                counterparty: seller,
                amount: credits-amount,
                total-price: total-cost,
                timestamp: stacks-block-height,
                is-buyer: true
            }
        )
        
        ;; Record trade for seller
        (map-set user-trade-history
            { user: seller, trade-id: seller-trade-count }
            {
                counterparty: tx-sender,
                amount: credits-amount,
                total-price: total-cost,
                timestamp: stacks-block-height,
                is-buyer: false
            }
        )
        
        (map-set user-trade-count tx-sender (+ buyer-trade-count u1))
        (map-set user-trade-count seller (+ seller-trade-count u1))
        
        ;; Mark trade as inactive
        (map-set trade-orders trade-id (merge trade { active: false }))
        
        (ok true)
    )
)

(define-public (cancel-trade-order (trade-id uint))
    (let
        (
            (trade (unwrap! (map-get? trade-orders trade-id) err-trade-not-found))
            (seller (get seller trade))
            (credits-amount (get credits-amount trade))
            (seller-data (unwrap! (map-get? users seller) err-not-found))
        )
        (asserts! (is-eq tx-sender seller) err-unauthorized)
        (asserts! (get active trade) err-trade-not-found)
        
        ;; Return credits to seller
        (map-set users seller (merge seller-data {
            credit-balance: (+ (get credit-balance seller-data) credits-amount)
        }))
        
        ;; Mark trade as inactive
        (map-set trade-orders trade-id (merge trade { active: false }))
        
        (ok true)
    )
)

(define-public (contribute-to-conservation-pool (amount uint))
    (let
        (
            (user-data (unwrap! (map-get? users tx-sender) err-not-found))
            (current-balance (get credit-balance user-data))
            (current-score (get conservation-score user-data))
        )
        (asserts! (is-account-active tx-sender) err-account-suspended)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (>= current-balance amount) err-insufficient-credits)
        
        (map-set users tx-sender (merge user-data {
            credit-balance: (- current-balance amount),
            conservation-score: (+ current-score u10)
        }))
        
        (var-set conservation-pool (+ (var-get conservation-pool) amount))
        (ok true)
    )
)

;; Read-Only Functions

(define-read-only (get-user-info (user principal))
    (ok (map-get? users user))
)

(define-read-only (get-credit-balance (user principal))
    (match (map-get? users user)
        user-data (ok (get credit-balance user-data))
        err-not-found
    )
)

(define-read-only (get-consumption-record (user principal) (consumption-id uint))
    (ok (map-get? consumption-history { user: user, consumption-id: consumption-id }))
)

(define-read-only (get-trade-order (trade-id uint))
    (ok (map-get? trade-orders trade-id))
)

(define-read-only (get-trade-history (user principal) (trade-id uint))
    (ok (map-get? user-trade-history { user: user, trade-id: trade-id }))
)

(define-read-only (get-total-credits-issued)
    (ok (var-get total-credits-issued))
)

(define-read-only (get-total-credits-consumed)
    (ok (var-get total-credits-consumed))
)

(define-read-only (get-total-users)
    (ok (var-get total-users-count))
)

(define-read-only (get-conservation-pool)
    (ok (var-get conservation-pool))
)

(define-read-only (get-system-stats)
    (ok {
        total-credits-issued: (var-get total-credits-issued),
        total-credits-consumed: (var-get total-credits-consumed),
        total-users: (var-get total-users-count),
        conservation-pool: (var-get conservation-pool),
        active-trades: (var-get trade-counter)
    })
)

