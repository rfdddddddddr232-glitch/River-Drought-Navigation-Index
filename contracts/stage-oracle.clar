;; Stage Oracle Contract
;; Gauge network assimilation and percentile anomalies
;;
;; This contract serves as the data oracle for river stage measurements,
;; providing authorized data submission, historical tracking, and percentile calculations.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-gauge (err u102))
(define-constant err-invalid-stage (err u103))
(define-constant err-future-timestamp (err u104))
(define-constant err-stale-data (err u105))
(define-constant err-gauge-exists (err u106))
(define-constant err-gauge-not-found (err u107))

;; Data Variables
(define-data-var total-gauges uint u0)
(define-data-var max-data-age-blocks uint u144) ;; ~24 hours in blocks

;; Data Maps

;; Authorized data providers
(define-map authorized-providers principal bool)

;; Gauge station registry
(define-map gauge-stations
  uint
  {
    gauge-id: uint,
    name: (string-ascii 50),
    location: (string-ascii 100),
    active: bool,
    created-at: uint
  }
)

;; Current stage readings
(define-map current-readings
  uint ;; gauge-id
  {
    stage-height: uint, ;; in centimeters
    timestamp: uint,
    stacks-block-height: uint,
    percentile: uint, ;; 0-100
    provider: principal
  }
)

;; Historical readings for percentile calculation
(define-map historical-readings
  { gauge-id: uint, reading-index: uint }
  {
    stage-height: uint,
    timestamp: uint,
    stacks-block-height: uint
  }
)

;; Track number of historical readings per gauge
(define-map gauge-reading-counts uint uint)

;; Percentile thresholds for anomaly detection
(define-map percentile-thresholds
  uint ;; gauge-id
  {
    p10: uint,  ;; 10th percentile - extreme low
    p25: uint,  ;; 25th percentile - low
    p50: uint,  ;; 50th percentile - median
    p75: uint,  ;; 75th percentile - high
    p90: uint   ;; 90th percentile - extreme high
  }
)

;; Private Functions

(define-private (is-authorized (provider principal))
  (default-to false (map-get? authorized-providers provider))
)

(define-private (calculate-percentile (stage-height uint) (gauge-id uint))
  (let
    (
      (thresholds (map-get? percentile-thresholds gauge-id))
    )
    (match thresholds
      threshold-data
        (if (<= stage-height (get p10 threshold-data))
          u10
          (if (<= stage-height (get p25 threshold-data))
            u25
            (if (<= stage-height (get p50 threshold-data))
              u50
              (if (<= stage-height (get p75 threshold-data))
                u75
                (if (<= stage-height (get p90 threshold-data))
                  u90
                  u100
                )
              )
            )
          )
        )
      u50 ;; default to median if no thresholds
    )
  )
)

;; Public Functions

;; Initialize contract owner as authorized provider
(map-set authorized-providers contract-owner true)

;; Add authorized data provider
(define-public (add-provider (provider principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-providers provider true))
  )
)

;; Remove authorized data provider
(define-public (remove-provider (provider principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-delete authorized-providers provider))
  )
)

;; Register a new gauge station
(define-public (register-gauge (name (string-ascii 50)) (location (string-ascii 100)))
  (let
    (
      (new-gauge-id (+ (var-get total-gauges) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? gauge-stations new-gauge-id)) err-gauge-exists)
    (map-set gauge-stations new-gauge-id {
      gauge-id: new-gauge-id,
      name: name,
      location: location,
      active: true,
      created-at: stacks-block-height
    })
    (map-set gauge-reading-counts new-gauge-id u0)
    (var-set total-gauges new-gauge-id)
    (ok new-gauge-id)
  )
)

;; Deactivate a gauge station
(define-public (deactivate-gauge (gauge-id uint))
  (let
    (
      (gauge (unwrap! (map-get? gauge-stations gauge-id) err-gauge-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set gauge-stations gauge-id (merge gauge { active: false })))
  )
)

;; Submit stage reading
(define-public (submit-reading (gauge-id uint) (stage-height uint) (timestamp uint))
  (let
    (
      (gauge (unwrap! (map-get? gauge-stations gauge-id) err-gauge-not-found))
      (reading-count (default-to u0 (map-get? gauge-reading-counts gauge-id)))
      (percentile (calculate-percentile stage-height gauge-id))
    )
    (asserts! (is-authorized tx-sender) err-unauthorized)
    (asserts! (get active gauge) err-invalid-gauge)
    (asserts! (> stage-height u0) err-invalid-stage)
    (asserts! (<= timestamp stacks-block-height) err-future-timestamp)
    
    ;; Update current reading
    (map-set current-readings gauge-id {
      stage-height: stage-height,
      timestamp: timestamp,
      stacks-block-height: stacks-block-height,
      percentile: percentile,
      provider: tx-sender
    })
    
    ;; Store in historical records
    (map-set historical-readings 
      { gauge-id: gauge-id, reading-index: reading-count }
      {
        stage-height: stage-height,
        timestamp: timestamp,
        stacks-block-height: stacks-block-height
      }
    )
    
    ;; Increment reading count
    (map-set gauge-reading-counts gauge-id (+ reading-count u1))
    
    (ok true)
  )
)

;; Set percentile thresholds for a gauge
(define-public (set-percentile-thresholds 
  (gauge-id uint)
  (p10 uint)
  (p25 uint)
  (p50 uint)
  (p75 uint)
  (p90 uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? gauge-stations gauge-id)) err-gauge-not-found)
    (ok (map-set percentile-thresholds gauge-id {
      p10: p10,
      p25: p25,
      p50: p50,
      p75: p75,
      p90: p90
    }))
  )
)

;; Read-only Functions

;; Get current reading for a gauge
(define-read-only (get-current-reading (gauge-id uint))
  (map-get? current-readings gauge-id)
)

;; Get gauge station info
(define-read-only (get-gauge-info (gauge-id uint))
  (map-get? gauge-stations gauge-id)
)

;; Get historical reading
(define-read-only (get-historical-reading (gauge-id uint) (reading-index uint))
  (map-get? historical-readings { gauge-id: gauge-id, reading-index: reading-index })
)

;; Get percentile thresholds
(define-read-only (get-percentile-thresholds (gauge-id uint))
  (map-get? percentile-thresholds gauge-id)
)

;; Get total number of gauges
(define-read-only (get-total-gauges)
  (ok (var-get total-gauges))
)

;; Get reading count for gauge
(define-read-only (get-reading-count (gauge-id uint))
  (ok (default-to u0 (map-get? gauge-reading-counts gauge-id)))
)

;; Check if provider is authorized
(define-read-only (is-provider-authorized (provider principal))
  (ok (is-authorized provider))
)

;; Check if data is stale
(define-read-only (is-data-stale (gauge-id uint))
  (match (map-get? current-readings gauge-id)
    reading
      (ok (> (- stacks-block-height (get stacks-block-height reading)) (var-get max-data-age-blocks)))
    (ok true)
  )
)

;; Get stage anomaly status
(define-read-only (get-anomaly-status (gauge-id uint))
  (match (map-get? current-readings gauge-id)
    reading
      (let ((percentile (get percentile reading)))
        (ok {
          percentile: percentile,
          status: (if (<= percentile u10)
                    "extreme-low"
                    (if (<= percentile u25)
                      "low"
                      (if (<= percentile u75)
                        "normal"
                        (if (<= percentile u90)
                          "high"
                          "extreme-high"
                        )
                      )
                    )
                  )
        })
      )
    err-gauge-not-found
  )
)

;; title: stage-oracle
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

