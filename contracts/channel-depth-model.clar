;; Channel Depth Model Contract
;; Bathymetry-adjusted navigability estimates by reach
;;
;; This contract translates river stage data into navigability metrics
;; by applying bathymetric adjustments and vessel draft requirements.

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-unauthorized (err u201))
(define-constant err-reach-not-found (err u202))
(define-constant err-reach-exists (err u203))
(define-constant err-invalid-depth (err u204))
(define-constant err-invalid-vessel-class (err u205))
(define-constant err-no-stage-data (err u206))

;; Navigability status codes
(define-constant status-full-navigation u1)
(define-constant status-restricted u2)
(define-constant status-impassable u3)

;; Data Variables
(define-data-var total-reaches uint u0)
(define-data-var oracle-contract principal tx-sender)

;; Data Maps

;; River reach definitions
(define-map river-reaches
  uint ;; reach-id
  {
    reach-id: uint,
    name: (string-ascii 50),
    start-mile: uint,
    end-mile: uint,
    gauge-id: uint,
    active: bool
  }
)

;; Bathymetric profiles for each reach
;; Channel bottom elevation relative to gauge datum (in cm)
(define-map bathymetric-data
  uint ;; reach-id
  {
    channel-bottom: uint,  ;; elevation in cm
    control-depth: uint,   ;; minimum controlling depth in cm
    chart-datum: uint,     ;; datum adjustment in cm
    last-survey: uint      ;; block height of last survey
  }
)

;; Vessel class requirements
(define-map vessel-classes
  uint ;; class-id
  {
    class-id: uint,
    name: (string-ascii 30),
    min-draft: uint,      ;; minimum draft in cm
    max-draft: uint,      ;; maximum draft in cm
    typical-draft: uint   ;; typical loaded draft in cm
  }
)

;; Current navigability status by reach
(define-map navigability-status
  uint ;; reach-id
  {
    available-depth: uint,
    status: uint,
    max-draft-allowed: uint,
    last-updated: uint,
    stage-height: uint
  }
)

;; Draft restrictions by reach and vessel class
(define-map draft-restrictions
  { reach-id: uint, class-id: uint }
  {
    is-passable: bool,
    draft-reduction: uint,  ;; required draft reduction in cm
    restriction-level: uint ;; 0=none, 1=light, 2=moderate, 3=severe
  }
)

;; Track vessel class count
(define-data-var total-vessel-classes uint u0)

;; Private Functions

(define-private (calculate-available-depth (stage-height uint) (channel-bottom uint) (chart-datum uint))
  (if (> stage-height channel-bottom)
    (+ (- stage-height channel-bottom) chart-datum)
    u0
  )
)

(define-private (determine-navigability-status (available-depth uint) (control-depth uint))
  (if (>= available-depth control-depth)
    status-full-navigation
    (if (>= available-depth (/ control-depth u2))
      status-restricted
      status-impassable
    )
  )
)

(define-private (calculate-restriction-level (draft-shortage uint) (typical-draft uint))
  (let
    (
      (shortage-pct (/ (* draft-shortage u100) typical-draft))
    )
    (if (> shortage-pct u30)
      u3  ;; severe
      (if (> shortage-pct u15)
        u2  ;; moderate
        (if (> shortage-pct u5)
          u1  ;; light
          u0  ;; none
        )
      )
    )
  )
)

;; Public Functions

;; Set oracle contract address
(define-public (set-oracle-contract (oracle principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (var-set oracle-contract oracle))
  )
)

;; Register a new river reach
(define-public (register-reach 
  (name (string-ascii 50))
  (start-mile uint)
  (end-mile uint)
  (gauge-id uint)
)
  (let
    (
      (new-reach-id (+ (var-get total-reaches) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-none (map-get? river-reaches new-reach-id)) err-reach-exists)
    (map-set river-reaches new-reach-id {
      reach-id: new-reach-id,
      name: name,
      start-mile: start-mile,
      end-mile: end-mile,
      gauge-id: gauge-id,
      active: true
    })
    (var-set total-reaches new-reach-id)
    (ok new-reach-id)
  )
)

;; Set bathymetric data for a reach
(define-public (set-bathymetric-data
  (reach-id uint)
  (channel-bottom uint)
  (control-depth uint)
  (chart-datum uint)
)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? river-reaches reach-id)) err-reach-not-found)
    (ok (map-set bathymetric-data reach-id {
      channel-bottom: channel-bottom,
      control-depth: control-depth,
      chart-datum: chart-datum,
      last-survey: stacks-block-height
    }))
  )
)

;; Register vessel class
(define-public (register-vessel-class
  (name (string-ascii 30))
  (min-draft uint)
  (max-draft uint)
  (typical-draft uint)
)
  (let
    (
      (new-class-id (+ (var-get total-vessel-classes) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set vessel-classes new-class-id {
      class-id: new-class-id,
      name: name,
      min-draft: min-draft,
      max-draft: max-draft,
      typical-draft: typical-draft
    })
    (var-set total-vessel-classes new-class-id)
    (ok new-class-id)
  )
)

;; Update navigability for a reach based on current stage
(define-public (update-navigability (reach-id uint) (stage-height uint))
  (let
    (
      (reach (unwrap! (map-get? river-reaches reach-id) err-reach-not-found))
      (bathy (unwrap! (map-get? bathymetric-data reach-id) err-reach-not-found))
      (available-depth (calculate-available-depth 
        stage-height 
        (get channel-bottom bathy)
        (get chart-datum bathy)
      ))
      (nav-status (determine-navigability-status available-depth (get control-depth bathy)))
      (max-draft (if (> available-depth u50) (- available-depth u50) u0))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set navigability-status reach-id {
      available-depth: available-depth,
      status: nav-status,
      max-draft-allowed: max-draft,
      last-updated: stacks-block-height,
      stage-height: stage-height
    })
    (ok true)
  )
)

;; Calculate draft restrictions for vessel class in reach
(define-public (calculate-restrictions (reach-id uint) (class-id uint))
  (let
    (
      (nav-data (unwrap! (map-get? navigability-status reach-id) err-reach-not-found))
      (vessel (unwrap! (map-get? vessel-classes class-id) err-invalid-vessel-class))
      (available-depth (get available-depth nav-data))
      (typical-draft (get typical-draft vessel))
      (is-passable (>= available-depth typical-draft))
      (draft-reduction (if is-passable u0 (- typical-draft available-depth)))
      (restriction-level (if is-passable u0 (calculate-restriction-level draft-reduction typical-draft)))
    )
    (map-set draft-restrictions { reach-id: reach-id, class-id: class-id } {
      is-passable: is-passable,
      draft-reduction: draft-reduction,
      restriction-level: restriction-level
    })
    (ok {
      is-passable: is-passable,
      draft-reduction: draft-reduction,
      restriction-level: restriction-level
    })
  )
)

;; Batch update navigability for all vessel classes in a reach
(define-public (update-all-restrictions (reach-id uint))
  (let
    (
      (nav-data (unwrap! (map-get? navigability-status reach-id) err-reach-not-found))
      (total-classes (var-get total-vessel-classes))
    )
    ;; In a real implementation, would loop through all classes
    ;; For now, return success if nav data exists
    (ok true)
  )
)

;; Read-only Functions

;; Get reach information
(define-read-only (get-reach-info (reach-id uint))
  (map-get? river-reaches reach-id)
)

;; Get bathymetric data
(define-read-only (get-bathymetric-data (reach-id uint))
  (map-get? bathymetric-data reach-id)
)

;; Get current navigability status
(define-read-only (get-navigability (reach-id uint))
  (map-get? navigability-status reach-id)
)

;; Get draft restrictions
(define-read-only (get-draft-restrictions (reach-id uint) (class-id uint))
  (map-get? draft-restrictions { reach-id: reach-id, class-id: class-id })
)

;; Get vessel class info
(define-read-only (get-vessel-class (class-id uint))
  (map-get? vessel-classes class-id)
)

;; Get total reaches
(define-read-only (get-total-reaches)
  (ok (var-get total-reaches))
)

;; Get total vessel classes
(define-read-only (get-total-vessel-classes)
  (ok (var-get total-vessel-classes))
)

;; Check if reach is navigable
(define-read-only (is-reach-navigable (reach-id uint))
  (match (map-get? navigability-status reach-id)
    nav-data
      (ok (is-eq (get status nav-data) status-full-navigation))
    (ok false)
  )
)

;; Get navigability summary
(define-read-only (get-navigability-summary (reach-id uint))
  (match (map-get? navigability-status reach-id)
    nav-data
      (ok {
        available-depth: (get available-depth nav-data),
        status-code: (get status nav-data),
        status-text: (if (is-eq (get status nav-data) status-full-navigation)
                       "full-navigation"
                       (if (is-eq (get status nav-data) status-restricted)
                         "restricted"
                         "impassable"
                       )
                     ),
        max-draft: (get max-draft-allowed nav-data)
      })
    err-reach-not-found
  )
)

;; Calculate theoretical depth for given stage
(define-read-only (calculate-depth-at-stage (reach-id uint) (stage-height uint))
  (match (map-get? bathymetric-data reach-id)
    bathy
      (ok (calculate-available-depth 
        stage-height
        (get channel-bottom bathy)
        (get chart-datum bathy)
      ))
    err-reach-not-found
  )
)

;; title: channel-depth-model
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

