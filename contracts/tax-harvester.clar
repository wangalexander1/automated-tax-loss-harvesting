;; title: tax-harvester
;; version:
;; summary:
;; description:

;; traits
;; Tax Harvester Smart Contract
;; Automated Tax Loss Harvesting Platform for DeFi
;; Optimizes after-tax returns while maintaining portfolio exposure

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED u100)
(define-constant ERR_INVALID_AMOUNT u101)
(define-constant ERR_INSUFFICIENT_BALANCE u102)
(define-constant ERR_WASH_SALE_VIOLATION u103)
(define-constant ERR_NOT_FOUND u104)
(define-constant ERR_INVALID_THRESHOLD u105)
(define-constant ERR_POSITION_LOCKED u106)
(define-constant ERR_INVALID_TAX_BRACKET u107)
(define-constant ERR_OPTIMIZATION_DISABLED u108)

;; Tax Brackets (simplified US tax rates in basis points)
(define-constant TAX_BRACKET_10 u1000)   ;; 10%
(define-constant TAX_BRACKET_12 u1200)   ;; 12%
(define-constant TAX_BRACKET_22 u2200)   ;; 22%
(define-constant TAX_BRACKET_24 u2400)   ;; 24%
(define-constant TAX_BRACKET_32 u3200)   ;; 32%
(define-constant TAX_BRACKET_35 u3500)   ;; 35%
(define-constant TAX_BRACKET_37 u3700)   ;; 37%

;; Loss Harvesting Thresholds
(define-constant MIN_HARVEST_THRESHOLD u100)    ;; $1.00 minimum loss
(define-constant MAX_HARVEST_THRESHOLD u100000) ;; $1000 maximum threshold
(define-constant WASH_SALE_PERIOD u2592000)     ;; 30 days in seconds

;; Position Status
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_HARVESTED u2)
(define-constant STATUS_WASH_SALE_PERIOD u3)
(define-constant STATUS_SYNTHETIC u4)
(define-constant STATUS_CLOSED u5)

;; Data Variables
(define-data-var next-position-id uint u1)
(define-data-var next-harvest-id uint u1)
(define-data-var total-tax-savings uint u0)
(define-data-var platform-fee-rate uint u100) ;; 1% in basis points

;; User Profiles
(define-map user-profiles
  principal
  {
    tax-bracket: uint, ;; marginal tax rate in basis points
    harvest-threshold: uint, ;; minimum loss amount to trigger harvest
    optimization-enabled: bool,
    total-harvested-losses: uint,
    total-tax-savings: uint,
    created-at: uint,
    last-harvest: uint
  }
)

;; Portfolio Positions
(define-map portfolio-positions
  { position-id: uint }
  {
    user: principal,
    asset-symbol: (string-ascii 10),
    asset-contract: principal,
    quantity: uint,
    cost-basis: uint,
    current-value: uint,
    purchase-date: uint,
    status: uint,
    wash-sale-end: (optional uint),
    synthetic-position-id: (optional uint),
    last-updated: uint
  }
)

;; Harvesting Transactions
(define-map harvest-transactions
  { harvest-id: uint }
  {
    position-id: uint,
    user: principal,
    harvested-loss: uint,
    tax-savings: uint,
    harvest-date: uint,
    replacement-asset: (optional principal),
    synthetic-created: bool,
    wash-sale-compliant: bool
  }
)

;; Synthetic Positions (for maintaining exposure during wash sale period)
(define-map synthetic-positions
  { synthetic-id: uint }
  {
    original-position-id: uint,
    user: principal,
    proxy-asset-symbol: (string-ascii 10),
    proxy-asset-contract: principal,
    quantity: uint,
    created-at: uint,
    expires-at: uint,
    correlation-score: uint, ;; 1-100, how closely correlated to original
    active: bool
  }
)

;; Asset Correlations (for finding suitable synthetic positions)
(define-map asset-correlations
  { asset-a: (string-ascii 10), asset-b: (string-ascii 10) }
  {
    correlation-coefficient: uint, ;; 1-100 scale
    beta: uint, ;; beta relationship in basis points
    last-updated: uint,
    data-points: uint
  }
)

;; Tax Optimization Rules
(define-map tax-rules
  { rule-id: uint }
  {
    rule-name: (string-ascii 50),
    min-loss-amount: uint,
    max-position-size: uint,
    required-holding-period: uint,
    tax-bracket-applicability: uint,
    active: bool,
    created-at: uint
  }
)

;; Wash Sale Tracking
(define-map wash-sale-tracker
  { user: principal, asset-symbol: (string-ascii 10) }
  {
    last-sale-date: uint,
    sale-amount: uint,
    wash-sale-end: uint,
    violations: uint
  }
)

;; Platform Performance Metrics
(define-map performance-metrics
  { period: (string-ascii 20) }
  {
    total-users: uint,
    total-positions: uint,
    total-harvested: uint,
    average-tax-savings: uint,
    platform-revenue: uint,
    efficiency-score: uint
  }
)

;; Market Data Integration
(define-map market-prices
  { asset-symbol: (string-ascii 10) }
  {
    current-price: uint,
    last-updated: uint,
    price-source: (string-ascii 30),
    volatility: uint, ;; annualized volatility in basis points
    daily-change: int ;; daily price change in basis points
  }
)

;; Authorized Price Oracles
(define-map authorized-oracles principal bool)

;; Counter variables
(define-map synthetic-counter uint uint)
(define-map rule-counter uint uint)

;; Read-only Functions

;; Get user profile
(define-read-only (get-user-profile (user principal))
  (map-get? user-profiles user)
)

;; Get portfolio position
(define-read-only (get-position (position-id uint))
  (map-get? portfolio-positions { position-id: position-id })
)

;; Get harvest transaction
(define-read-only (get-harvest-transaction (harvest-id uint))
  (map-get? harvest-transactions { harvest-id: harvest-id })
)

;; Get synthetic position
(define-read-only (get-synthetic-position (synthetic-id uint))
  (map-get? synthetic-positions { synthetic-id: synthetic-id })
)

;; Get asset correlation
(define-read-only (get-asset-correlation (asset-a (string-ascii 10)) (asset-b (string-ascii 10)))
  (map-get? asset-correlations { asset-a: asset-a, asset-b: asset-b })
)

;; Get market price
(define-read-only (get-market-price (asset-symbol (string-ascii 10)))
  (map-get? market-prices { asset-symbol: asset-symbol })
)

;; Calculate potential tax savings
(define-read-only (calculate-tax-savings (loss-amount uint) (tax-bracket uint))
  (/ (* loss-amount tax-bracket) u10000)
)

;; Check if position qualifies for harvesting
(define-read-only (qualifies-for-harvest (position-id uint))
  (let
    (
      (position (unwrap! (get-position position-id) false))
      (user-profile (unwrap! (get-user-profile (get user position)) false))
      (current-loss (if (> (get cost-basis position) (get current-value position))
                     (- (get cost-basis position) (get current-value position))
                     u0))
    )
    (and
      (get optimization-enabled user-profile)
      (>= current-loss (get harvest-threshold user-profile))
      (is-eq (get status position) STATUS_ACTIVE)
      (not (is-in-wash-sale-period (get user position) (get asset-symbol position)))
    )
  )
)

;; Check if asset is in wash sale period
(define-read-only (is-in-wash-sale-period (user principal) (asset-symbol (string-ascii 10)))
  (let
    (
      (wash-sale-info (map-get? wash-sale-tracker { user: user, asset-symbol: asset-symbol }))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
    (match wash-sale-info
      some-info (> (get wash-sale-end some-info) current-time)
      false
    )
  )
)

;; Calculate portfolio unrealized losses
(define-read-only (calculate-unrealized-losses (user principal))
  ;; Simplified - in production would iterate through all user positions
  u1000
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-positions: (- (var-get next-position-id) u1),
    total-harvests: (- (var-get next-harvest-id) u1),
    total-tax-savings: (var-get total-tax-savings),
    platform-fee-rate: (var-get platform-fee-rate)
  }
)

;; Public Functions

;; Create user profile
(define-public (create-user-profile
  (tax-bracket uint)
  (harvest-threshold uint)
  )
  (let
    (
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
    (begin
      ;; Verify tax bracket is valid
      (asserts! (<= tax-bracket TAX_BRACKET_37) (err ERR_INVALID_TAX_BRACKET))
      ;; Verify harvest threshold is reasonable
      (asserts! (and (>= harvest-threshold MIN_HARVEST_THRESHOLD)
                    (<= harvest-threshold MAX_HARVEST_THRESHOLD)) (err ERR_INVALID_THRESHOLD))
      
      ;; Create user profile
      (map-set user-profiles
        tx-sender
        {
          tax-bracket: tax-bracket,
          harvest-threshold: harvest-threshold,
          optimization-enabled: true,
          total-harvested-losses: u0,
          total-tax-savings: u0,
          created-at: current-time,
          last-harvest: u0
        }
      )
      
      (ok true)
    )
  )
)

;; Add portfolio position
(define-public (add-position
  (asset-symbol (string-ascii 10))
  (asset-contract principal)
  (quantity uint)
  (cost-basis uint)
  )
  (let
    (
      (position-id (var-get next-position-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (market-price-info (get-market-price asset-symbol))
      (current-value (match market-price-info
                       some-price (* quantity (get current-price some-price))
                       (* quantity cost-basis))) ;; fallback to cost basis
    )
    (begin
      ;; Verify user has profile
      (asserts! (is-some (get-user-profile tx-sender)) (err ERR_NOT_AUTHORIZED))
      ;; Verify amounts are valid
      (asserts! (and (> quantity u0) (> cost-basis u0)) (err ERR_INVALID_AMOUNT))
      
      ;; Create position
      (map-set portfolio-positions
        { position-id: position-id }
        {
          user: tx-sender,
          asset-symbol: asset-symbol,
          asset-contract: asset-contract,
          quantity: quantity,
          cost-basis: cost-basis,
          current-value: current-value,
          purchase-date: current-time,
          status: STATUS_ACTIVE,
          wash-sale-end: none,
          synthetic-position-id: none,
          last-updated: current-time
        }
      )
      
      ;; Update position counter
      (var-set next-position-id (+ position-id u1))
      
      (ok position-id)
    )
  )
)

;; Execute tax loss harvest
(define-public (harvest-tax-loss (position-id uint))
  (let
    (
      (position (unwrap! (get-position position-id) (err ERR_NOT_FOUND)))
      (user-profile (unwrap! (get-user-profile (get user position)) (err ERR_NOT_FOUND)))
      (harvest-id (var-get next-harvest-id))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
      (realized-loss (if (> (get cost-basis position) (get current-value position))
                      (- (get cost-basis position) (get current-value position))
                      u0))
      (tax-savings (calculate-tax-savings realized-loss (get tax-bracket user-profile)))
    )
    (begin
      ;; Verify caller owns the position
      (asserts! (is-eq tx-sender (get user position)) (err ERR_NOT_AUTHORIZED))
      ;; Verify position qualifies for harvesting
      (asserts! (qualifies-for-harvest position-id) (err ERR_OPTIMIZATION_DISABLED))
      ;; Verify there's actually a loss to harvest
      (asserts! (> realized-loss u0) (err ERR_INVALID_AMOUNT))
      
      ;; Update position status
      (map-set portfolio-positions
        { position-id: position-id }
        (merge position {
          status: STATUS_HARVESTED,
          last-updated: current-time
        })
      )
      
      ;; Record harvest transaction
      (map-set harvest-transactions
        { harvest-id: harvest-id }
        {
          position-id: position-id,
          user: tx-sender,
          harvested-loss: realized-loss,
          tax-savings: tax-savings,
          harvest-date: current-time,
          replacement-asset: none,
          synthetic-created: false,
          wash-sale-compliant: true
        }
      )
      
      ;; Update wash sale tracker
      (map-set wash-sale-tracker
        { user: tx-sender, asset-symbol: (get asset-symbol position) }
        {
          last-sale-date: current-time,
          sale-amount: realized-loss,
          wash-sale-end: (+ current-time WASH_SALE_PERIOD),
          violations: u0
        }
      )
      
      ;; Update user profile
      (map-set user-profiles
        tx-sender
        (merge user-profile {
          total-harvested-losses: (+ (get total-harvested-losses user-profile) realized-loss),
          total-tax-savings: (+ (get total-tax-savings user-profile) tax-savings),
          last-harvest: current-time
        })
      )
      
      ;; Update platform statistics
      (var-set next-harvest-id (+ harvest-id u1))
      (var-set total-tax-savings (+ (var-get total-tax-savings) tax-savings))
      
      (ok harvest-id)
    )
  )
)

;; Create synthetic position to maintain exposure
(define-public (create-synthetic-position
  (original-position-id uint)
  (proxy-asset-symbol (string-ascii 10))
  (proxy-asset-contract principal)
  (correlation-score uint)
  )
  (let
    (
      (synthetic-id (+ (default-to u0 (map-get? synthetic-counter u0)) u1))
      (original-position (unwrap! (get-position original-position-id) (err ERR_NOT_FOUND)))
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
    (begin
      ;; Verify caller owns the original position
      (asserts! (is-eq tx-sender (get user original-position)) (err ERR_NOT_AUTHORIZED))
      ;; Verify correlation score is reasonable
      (asserts! (and (>= correlation-score u70) (<= correlation-score u100)) (err ERR_INVALID_AMOUNT))
      
      ;; Create synthetic position
      (map-set synthetic-positions
        { synthetic-id: synthetic-id }
        {
          original-position-id: original-position-id,
          user: tx-sender,
          proxy-asset-symbol: proxy-asset-symbol,
          proxy-asset-contract: proxy-asset-contract,
          quantity: (get quantity original-position),
          created-at: current-time,
          expires-at: (+ current-time WASH_SALE_PERIOD),
          correlation-score: correlation-score,
          active: true
        }
      )
      
      ;; Link synthetic position to original
      (map-set portfolio-positions
        { position-id: original-position-id }
        (merge original-position {
          status: STATUS_SYNTHETIC,
          synthetic-position-id: (some synthetic-id)
        })
      )
      
      ;; Update synthetic counter
      (map-set synthetic-counter u0 synthetic-id)
      
      (ok synthetic-id)
    )
  )
)

;; Update market price (authorized oracles only)
(define-public (update-market-price
  (asset-symbol (string-ascii 10))
  (price uint)
  (volatility uint)
  (daily-change int)
  )
  (let
    (
      (current-time (unwrap-panic (get-stacks-block-info? time (- stacks-block-height u1))))
    )
    (begin
      ;; Verify caller is authorized oracle
      (asserts! (default-to false (map-get? authorized-oracles tx-sender)) (err ERR_NOT_AUTHORIZED))
      ;; Verify price is positive
      (asserts! (> price u0) (err ERR_INVALID_AMOUNT))
      
      ;; Update market price
      (map-set market-prices
        { asset-symbol: asset-symbol }
        {
          current-price: price,
          last-updated: current-time,
          price-source: "oracle",
          volatility: volatility,
          daily-change: daily-change
        }
      )
      
      (ok true)
    )
  )
)

;; Authorize price oracle
(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) (err ERR_NOT_AUTHORIZED))
    (ok (map-set authorized-oracles oracle true))
  )
)

;; Toggle optimization for user
(define-public (toggle-optimization (enabled bool))
  (let
    (
      (user-profile (unwrap! (get-user-profile tx-sender) (err ERR_NOT_FOUND)))
    )
    (begin
      (map-set user-profiles
        tx-sender
        (merge user-profile { optimization-enabled: enabled })
      )
      (ok enabled)
    )
  )
)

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

