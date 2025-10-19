;; first-aid-station-registry
;; Track first aid kits with supply inventory, expiration dates, and accessibility features

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_STATION_NOT_FOUND (err u404))
(define-constant ERR_INVALID_COORDINATES (err u400))
(define-constant ERR_STATION_EXISTS (err u409))
(define-constant ERR_INVALID_SUPPLY_DATA (err u402))
(define-constant ERR_ACCESS_DENIED (err u403))
(define-constant ERR_INVALID_EXPIRY (err u405))
(define-constant MAX_DESCRIPTION_LENGTH u500)
(define-constant MAX_SUPPLIES u50)

;; data maps and vars
(define-data-var station-counter uint u0)
(define-data-var total-active-stations uint u0)

;; Station registry with comprehensive tracking
(define-map stations uint {
  station-id: uint,
  owner: principal,
  latitude: int,
  longitude: int,
  description: (string-ascii 500),
  is-public: bool,
  accessibility-features: uint, ;; bitfield for various accessibility options
  installation-date: uint,
  last-inspection: uint,
  status: uint, ;; 0=inactive, 1=active, 2=maintenance, 3=emergency-use
  emergency-contact: (optional principal),
  certified-responders: uint
})

;; Supply inventory tracking
(define-map supplies { station-id: uint, supply-type: uint } {
  item-name: (string-ascii 100),
  quantity: uint,
  minimum-required: uint,
  expiration-date: uint,
  last-restocked: uint,
  supplier: (optional principal),
  batch-number: (string-ascii 50),
  is-critical: bool
})

;; Station managers and permissions
(define-map station-managers { station-id: uint, manager: principal } {
  permission-level: uint, ;; 1=read, 2=update, 3=admin
  granted-date: uint,
  granted-by: principal
})

;; Emergency access log
(define-map emergency-access uint {
  station-id: uint,
  accessed-by: principal,
  access-time: uint,
  supplies-used: (list 10 uint),
  emergency-type: uint,
  response-time: uint
})

;; Accessibility features bitfield mapping
;; Bit 0: Wheelchair accessible
;; Bit 1: Braille labels
;; Bit 2: Audio alerts
;; Bit 3: Large print signage
;; Bit 4: Ground level access
;; Bit 5: Well-lit area

;; private functions
(define-private (is-valid-coordinates (lat int) (lng int))
  (and 
    (>= lat -90000000) (<= lat 90000000)  ;; Latitude in micro-degrees
    (>= lng -180000000) (<= lng 180000000) ;; Longitude in micro-degrees
  )
)

(define-private (is-station-manager (station-id uint) (user principal))
  (> (default-to u0
      (get permission-level
        (map-get? station-managers { station-id: station-id, manager: user })
      )
    ) u0
  )
)

(define-private (has-permission (station-id uint) (user principal) (required-level uint))
  (let ((station-data (unwrap! (map-get? stations station-id) false))
        (permission (default-to u0 
          (get permission-level
            (map-get? station-managers { station-id: station-id, manager: user })
          )
        )))
    (or 
      (is-eq user (get owner station-data))
      (>= permission required-level)
    )
  )
)

(define-private (calculate-supply-status (station-id uint))
  (let ((critical-supplies (filter check-critical-supply (list u1 u2 u3 u4 u5))))
    (len critical-supplies)
  )
)

(define-private (check-critical-supply (supply-type uint))
  (match (map-get? supplies { station-id: u1, supply-type: supply-type })
    supply-data (and 
      (get is-critical supply-data)
      (< (get quantity supply-data) (get minimum-required supply-data))
    )
    false
  )
)

;; public functions

;; Register a new first aid station
(define-public (register-station 
  (latitude int) 
  (longitude int)
  (description (string-ascii 500))
  (is-public bool)
  (accessibility-features uint)
  (emergency-contact (optional principal))
)
  (let ((new-station-id (+ (var-get station-counter) u1)))
    (asserts! (is-valid-coordinates latitude longitude) ERR_INVALID_COORDINATES)
    (asserts! (<= (len description) MAX_DESCRIPTION_LENGTH) ERR_INVALID_SUPPLY_DATA)
    
    ;; Create station record
    (map-set stations new-station-id {
      station-id: new-station-id,
      owner: tx-sender,
      latitude: latitude,
      longitude: longitude,
      description: description,
      is-public: is-public,
      accessibility-features: accessibility-features,
      installation-date: burn-block-height,
      last-inspection: burn-block-height,
      status: u1, ;; Active status
      emergency-contact: emergency-contact,
      certified-responders: u0
    })
    
    ;; Grant admin permission to station owner
    (map-set station-managers { station-id: new-station-id, manager: tx-sender } {
      permission-level: u3,
      granted-date: burn-block-height,
      granted-by: tx-sender
    })
    
    ;; Update counters
    (var-set station-counter new-station-id)
    (var-set total-active-stations (+ (var-get total-active-stations) u1))
    
    (ok new-station-id)
  )
)

;; Add or update supply information
(define-public (update-supply 
  (station-id uint)
  (supply-type uint)
  (item-name (string-ascii 100))
  (quantity uint)
  (minimum-required uint)
  (expiration-date uint)
  (supplier (optional principal))
  (batch-number (string-ascii 50))
  (is-critical bool)
)
  (let ((station-data (unwrap! (map-get? stations station-id) ERR_STATION_NOT_FOUND)))
    (asserts! (has-permission station-id tx-sender u2) ERR_ACCESS_DENIED)
    (asserts! (>= expiration-date burn-block-height) ERR_INVALID_EXPIRY)
    
    (map-set supplies { station-id: station-id, supply-type: supply-type } {
      item-name: item-name,
      quantity: quantity,
      minimum-required: minimum-required,
      expiration-date: expiration-date,
      last-restocked: burn-block-height,
      supplier: supplier,
      batch-number: batch-number,
      is-critical: is-critical
    })
    
    (ok true)
  )
)

;; Grant manager permissions
(define-public (grant-manager-permission 
  (station-id uint)
  (manager principal)
  (permission-level uint)
)
  (let ((station-data (unwrap! (map-get? stations station-id) ERR_STATION_NOT_FOUND)))
    (asserts! (is-eq tx-sender (get owner station-data)) ERR_NOT_AUTHORIZED)
    (asserts! (<= permission-level u3) ERR_INVALID_SUPPLY_DATA)
    
    (map-set station-managers { station-id: station-id, manager: manager } {
      permission-level: permission-level,
      granted-date: burn-block-height,
      granted-by: tx-sender
    })
    
    (ok true)
  )
)

;; Record emergency access
(define-public (record-emergency-access 
  (station-id uint)
  (supplies-used (list 10 uint))
  (emergency-type uint)
  (response-time uint)
)
  (let ((station-data (unwrap! (map-get? stations station-id) ERR_STATION_NOT_FOUND))
        (access-id (+ (var-get station-counter) u1000)))
    (asserts! (get is-public station-data) ERR_ACCESS_DENIED)
    
    (map-set emergency-access access-id {
      station-id: station-id,
      accessed-by: tx-sender,
      access-time: burn-block-height,
      supplies-used: supplies-used,
      emergency-type: emergency-type,
      response-time: response-time
    })
    
    (ok access-id)
  )
)

;; Update station status
(define-public (update-station-status (station-id uint) (new-status uint))
  (let ((station-data (unwrap! (map-get? stations station-id) ERR_STATION_NOT_FOUND)))
    (asserts! (has-permission station-id tx-sender u2) ERR_ACCESS_DENIED)
    (asserts! (<= new-status u3) ERR_INVALID_SUPPLY_DATA)
    
    (map-set stations station-id 
      (merge station-data { status: new-status, last-inspection: burn-block-height })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get station details
(define-read-only (get-station (station-id uint))
  (map-get? stations station-id)
)

;; Get supply information
(define-read-only (get-supply (station-id uint) (supply-type uint))
  (map-get? supplies { station-id: station-id, supply-type: supply-type })
)

;; Get stations by location (within range) - simplified version
(define-read-only (get-stations-in-area (center-lat int) (center-lng int) (radius int))
  (list u1 u2 u3 u4 u5) ;; Simplified return - in practice would filter by location
)

;; Get emergency access log
(define-read-only (get-emergency-access (access-id uint))
  (map-get? emergency-access access-id)
)

;; Get total active stations
(define-read-only (get-total-active-stations)
  (var-get total-active-stations)
)

;; Check if station needs resupply
(define-read-only (needs-resupply (station-id uint))
  (> (calculate-supply-status station-id) u0)
)
