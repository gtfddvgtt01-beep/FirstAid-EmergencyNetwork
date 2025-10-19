;; supply-management-monitor
;; Monitor bandage stock, medication expiration, and coordinate resupply of emergency materials

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_SUPPLY_NOT_FOUND (err u404))
(define-constant ERR_INVALID_QUANTITY (err u400))
(define-constant ERR_INVALID_EXPIRY (err u405))
(define-constant ERR_SUPPLIER_NOT_FOUND (err u406))
(define-constant ERR_ORDER_NOT_FOUND (err u407))
(define-constant ERR_INVALID_THRESHOLD (err u408))
(define-constant ERR_DUPLICATE_ORDER (err u409))
(define-constant MAX_BATCH_SIZE u100)
(define-constant CRITICAL_THRESHOLD_DAYS u30)
(define-constant LOW_STOCK_MULTIPLIER u2)

;; Supply type constants
(define-constant SUPPLY_BANDAGES u1)
(define-constant SUPPLY_ANTISEPTIC u2)
(define-constant SUPPLY_PAIN_RELIEF u3)
(define-constant SUPPLY_FIRST_AID_TAPE u4)
(define-constant SUPPLY_THERMOMETER u5)
(define-constant SUPPLY_SCISSORS u6)
(define-constant SUPPLY_GLOVES u7)
(define-constant SUPPLY_CPR_MASK u8)

;; data vars
(define-data-var supply-order-counter uint u0)
(define-data-var total-supply-locations uint u0)
(define-data-var emergency-resupply-threshold uint u5)

;; Supply inventory with detailed tracking
(define-map supply-inventory { location-id: uint, supply-type: uint } {
  current-stock: uint,
  minimum-threshold: uint,
  maximum-capacity: uint,
  reorder-point: uint,
  unit-cost: uint,
  supplier-id: uint,
  last-updated: uint,
  expiration-date: uint,
  batch-numbers: (list 10 (string-ascii 50)),
  usage-rate: uint, ;; units per day average
  storage-temperature: int, ;; celsius * 100 for precision
  is-temperature-sensitive: bool
})

;; Supplier registry and management
(define-map suppliers uint {
  supplier-id: uint,
  name: (string-ascii 200),
  contact-info: (string-ascii 300),
  reliability-score: uint, ;; 0-100 rating
  average-delivery-time: uint, ;; days
  supplies-offered: (list 20 uint),
  is-emergency-supplier: bool,
  last-delivery: uint,
  total-orders-fulfilled: uint,
  contract-expiry: uint
})

;; Supply orders and resupply coordination
(define-map supply-orders uint {
  order-id: uint,
  location-id: uint,
  supplier-id: uint,
  order-date: uint,
  expected-delivery: uint,
  order-status: uint, ;; 0=pending, 1=confirmed, 2=shipped, 3=delivered, 4=cancelled
  items: (list 20 { supply-type: uint, quantity: uint, unit-price: uint }),
  total-cost: uint,
  priority-level: uint, ;; 1=routine, 2=urgent, 3=emergency
  delivery-address: (string-ascii 200),
  special-instructions: (string-ascii 300)
})

;; Expiration monitoring and alerts
(define-map expiration-alerts uint {
  alert-id: uint,
  location-id: uint,
  supply-type: uint,
  expiry-date: uint,
  days-until-expiry: uint,
  quantity-affected: uint,
  alert-level: uint, ;; 1=warning, 2=urgent, 3=critical
  created-date: uint,
  acknowledged: bool,
  action-taken: (optional (string-ascii 200))
})

;; Usage tracking and analytics
(define-map usage-history { location-id: uint, date: uint } {
  supplies-used: (list 10 { supply-type: uint, quantity: uint }),
  usage-reason: uint, ;; 1=training, 2=emergency, 3=maintenance, 4=other
  recorded-by: principal,
  notes: (string-ascii 200)
})

;; Location registry for supply monitoring
(define-map monitored-locations uint {
  location-id: uint,
  name: (string-ascii 200),
  manager: principal,
  location-type: uint, ;; 1=station, 2=vehicle, 3=building, 4=event
  monitoring-enabled: bool,
  last-inventory: uint,
  automatic-reorder: bool,
  emergency-priority: bool
})

;; private functions
(define-private (calculate-reorder-quantity (location-id uint) (supply-type uint))
  (match (map-get? supply-inventory { location-id: location-id, supply-type: supply-type })
    inventory-data 
      (let ((usage-rate (get usage-rate inventory-data))
            (days-to-restock u14)) ;; 2 weeks standard restock time
        (+ 
          (- (get maximum-capacity inventory-data) (get current-stock inventory-data))
          (* usage-rate days-to-restock)
        )
      )
    u0
  )
)

(define-private (is-location-manager (location-id uint) (user principal))
  (match (map-get? monitored-locations location-id)
    location-data (is-eq user (get manager location-data))
    false
  )
)

(define-private (calculate-days-until-expiry (expiry-date uint))
  (if (> expiry-date burn-block-height) ;; Using burn-block-height as block height proxy
    (/ (- expiry-date burn-block-height) u144) ;; Assuming 144 blocks per day
    u0
  )
)

(define-private (get-alert-level (days-until-expiry uint))
  (if (<= days-until-expiry u7)
    u3 ;; Critical
    (if (<= days-until-expiry u30)
      u2 ;; Urgent
      u1 ;; Warning
    )
  )
)

(define-private (needs-emergency-resupply (location-id uint) (supply-type uint))
  (match (map-get? supply-inventory { location-id: location-id, supply-type: supply-type })
    inventory-data 
      (< (get current-stock inventory-data) 
         (/ (get minimum-threshold inventory-data) u2)) ;; Less than half minimum
    false
  )
)

(define-private (find-best-supplier (supply-type uint) (is-emergency bool))
  ;; Simplified supplier selection - in practice would check multiple factors
  (if is-emergency u1 u2) ;; Return supplier ID based on emergency status
)

;; public functions

;; Register a new supply location for monitoring
(define-public (register-location 
  (name (string-ascii 200))
  (location-type uint)
  (emergency-priority bool)
)
  (let ((new-location-id (+ (var-get total-supply-locations) u1)))
    (map-set monitored-locations new-location-id {
      location-id: new-location-id,
      name: name,
      manager: tx-sender,
      location-type: location-type,
      monitoring-enabled: true,
      last-inventory: burn-block-height,
      automatic-reorder: false,
      emergency-priority: emergency-priority
    })
    
    (var-set total-supply-locations new-location-id)
    (ok new-location-id)
  )
)

;; Add or update supply inventory
(define-public (update-inventory
  (location-id uint)
  (supply-type uint)
  (current-stock uint)
  (minimum-threshold uint)
  (maximum-capacity uint)
  (expiration-date uint)
  (batch-numbers (list 10 (string-ascii 50)))
  (storage-temperature int)
  (is-temperature-sensitive bool)
)
  (let ((location-data (unwrap! (map-get? monitored-locations location-id) ERR_SUPPLY_NOT_FOUND)))
    (asserts! (is-location-manager location-id tx-sender) ERR_NOT_AUTHORIZED)
    (asserts! (<= minimum-threshold maximum-capacity) ERR_INVALID_THRESHOLD)
    (asserts! (>= expiration-date burn-block-height) ERR_INVALID_EXPIRY)
    
    (map-set supply-inventory { location-id: location-id, supply-type: supply-type } {
      current-stock: current-stock,
      minimum-threshold: minimum-threshold,
      maximum-capacity: maximum-capacity,
      reorder-point: (* minimum-threshold LOW_STOCK_MULTIPLIER),
      unit-cost: u0, ;; To be updated separately
      supplier-id: u0,
      last-updated: burn-block-height,
      expiration-date: expiration-date,
      batch-numbers: batch-numbers,
      usage-rate: u1, ;; Default usage rate
      storage-temperature: storage-temperature,
      is-temperature-sensitive: is-temperature-sensitive
    })
    
    ;; Check if expiration alert needed
    (let ((days-until-expiry (calculate-days-until-expiry expiration-date)))
      (if (<= days-until-expiry CRITICAL_THRESHOLD_DAYS)
        (begin
          (unwrap-panic (create-expiration-alert location-id supply-type expiration-date days-until-expiry current-stock))
          true
        )
        true
      )
    )
    
    (ok true)
  )
)

;; Record supply usage and update inventory
(define-public (record-usage 
  (location-id uint)
  (supplies-used (list 10 { supply-type: uint, quantity: uint }))
  (usage-reason uint)
  (notes (string-ascii 200))
)
  (let ((location-data (unwrap! (map-get? monitored-locations location-id) ERR_SUPPLY_NOT_FOUND)))
    (asserts! (is-location-manager location-id tx-sender) ERR_NOT_AUTHORIZED)
    
    ;; Record usage history
    (map-set usage-history { location-id: location-id, date: burn-block-height } {
      supplies-used: supplies-used,
      usage-reason: usage-reason,
      recorded-by: tx-sender,
      notes: notes
    })
    
    ;; Process each supply item individually
    (unwrap-panic (process-supplies-usage location-id supplies-used))
    
    (ok true)
  )
)

;; Create automated supply order
(define-public (create-supply-order 
  (location-id uint)
  (supplier-id uint)
  (items (list 20 { supply-type: uint, quantity: uint, unit-price: uint }))
  (priority-level uint)
  (special-instructions (string-ascii 300))
)
  (let ((new-order-id (+ (var-get supply-order-counter) u1))
        (location-data (unwrap! (map-get? monitored-locations location-id) ERR_SUPPLY_NOT_FOUND))
        (supplier-data (unwrap! (map-get? suppliers supplier-id) ERR_SUPPLIER_NOT_FOUND)))
    
    (asserts! (is-location-manager location-id tx-sender) ERR_NOT_AUTHORIZED)
    
    (let ((total-cost (fold calculate-order-cost items u0))
          (expected-delivery (+ burn-block-height (* (get average-delivery-time supplier-data) u144))))
      
      (map-set supply-orders new-order-id {
        order-id: new-order-id,
        location-id: location-id,
        supplier-id: supplier-id,
        order-date: burn-block-height,
        expected-delivery: expected-delivery,
        order-status: u0, ;; Pending
        items: items,
        total-cost: total-cost,
        priority-level: priority-level,
        delivery-address: (get name location-data),
        special-instructions: special-instructions
      })
      
      (var-set supply-order-counter new-order-id)
      (ok new-order-id)
    )
  )
)

;; Register supplier
(define-public (register-supplier
  (name (string-ascii 200))
  (contact-info (string-ascii 300))
  (supplies-offered (list 20 uint))
  (average-delivery-time uint)
  (is-emergency-supplier bool)
  (contract-expiry uint)
)
  (let ((supplier-id (+ (var-get supply-order-counter) u500)))
    (map-set suppliers supplier-id {
      supplier-id: supplier-id,
      name: name,
      contact-info: contact-info,
      reliability-score: u50, ;; Default score
      average-delivery-time: average-delivery-time,
      supplies-offered: supplies-offered,
      is-emergency-supplier: is-emergency-supplier,
      last-delivery: u0,
      total-orders-fulfilled: u0,
      contract-expiry: contract-expiry
    })
    
    (ok supplier-id)
  )
)

;; Update order status
(define-public (update-order-status (order-id uint) (new-status uint))
  (let ((order-data (unwrap! (map-get? supply-orders order-id) ERR_ORDER_NOT_FOUND)))
    ;; Allow supplier or location manager to update
    (asserts! 
      (or 
        (is-location-manager (get location-id order-data) tx-sender)
        (is-eq tx-sender CONTRACT_OWNER)
      ) 
      ERR_NOT_AUTHORIZED
    )
    
    (map-set supply-orders order-id 
      (merge order-data { order-status: new-status })
    )
    
    (ok true)
  )
)

;; Simple approach - process first supply item only for now
(define-private (process-supplies-usage (location-id uint) (supplies-used (list 10 { supply-type: uint, quantity: uint })))
  (if (> (len supplies-used) u0)
    (match (element-at supplies-used u0)
      usage-item (process-single-usage location-id usage-item)
      (ok true)
    )
    (ok true)
  )
)

;; Helper function for processing a single usage item
(define-private (process-single-usage 
  (location-id uint)
  (usage-item { supply-type: uint, quantity: uint })
)
  (let ((supply-type (get supply-type usage-item))
        (quantity-used (get quantity usage-item)))
    (match (map-get? supply-inventory { location-id: location-id, supply-type: supply-type })
      inventory-data 
        (let ((new-stock (if (>= (get current-stock inventory-data) quantity-used)
                            (- (get current-stock inventory-data) quantity-used)
                            u0)))
          (map-set supply-inventory { location-id: location-id, supply-type: supply-type }
            (merge inventory-data { 
              current-stock: new-stock,
              last-updated: burn-block-height
            })
          )
          (ok true)
        )
      (ok false)
    )
  )
)

;; Helper function for calculating order cost
(define-private (calculate-order-cost 
  (item { supply-type: uint, quantity: uint, unit-price: uint })
  (current-total uint)
)
  (+ current-total (* (get quantity item) (get unit-price item)))
)

;; Create expiration alert
(define-private (create-expiration-alert 
  (location-id uint)
  (supply-type uint)
  (expiry-date uint)
  (days-until-expiry uint)
  (quantity-affected uint)
)
  (let ((alert-id (+ (var-get supply-order-counter) u2000)))
    (map-set expiration-alerts alert-id {
      alert-id: alert-id,
      location-id: location-id,
      supply-type: supply-type,
      expiry-date: expiry-date,
      days-until-expiry: days-until-expiry,
      quantity-affected: quantity-affected,
      alert-level: (get-alert-level days-until-expiry),
      created-date: burn-block-height,
      acknowledged: false,
      action-taken: none
    })
    (ok alert-id)
  )
)

;; Trigger automatic reorder
(define-private (trigger-automatic-reorder (location-id uint) (supply-type uint))
  (let ((location-data (unwrap! (map-get? monitored-locations location-id) ERR_SUPPLY_NOT_FOUND)))
    (if (get automatic-reorder location-data)
      (let ((reorder-quantity (calculate-reorder-quantity location-id supply-type))
            (best-supplier (find-best-supplier supply-type (get emergency-priority location-data))))
        (create-supply-order 
          location-id
          best-supplier
          (list { supply-type: supply-type, quantity: reorder-quantity, unit-price: u100 })
          (if (get emergency-priority location-data) u3 u1)
          "Automatic reorder triggered by low stock"
        )
      )
      (ok u0)
    )
  )
)

;; read only functions

;; Get inventory status for a location
(define-read-only (get-inventory (location-id uint) (supply-type uint))
  (map-get? supply-inventory { location-id: location-id, supply-type: supply-type })
)

;; Get supply order details
(define-read-only (get-order (order-id uint))
  (map-get? supply-orders order-id)
)

;; Get supplier information
(define-read-only (get-supplier (supplier-id uint))
  (map-get? suppliers supplier-id)
)

;; Get expiration alerts for a location
(define-read-only (get-expiration-alerts (alert-id uint))
  (map-get? expiration-alerts alert-id)
)

;; Check if location needs resupply
(define-read-only (check-resupply-needed (location-id uint) (supply-type uint))
  (match (map-get? supply-inventory { location-id: location-id, supply-type: supply-type })
    inventory-data 
      (<= (get current-stock inventory-data) (get reorder-point inventory-data))
    false
  )
)

;; Get location details
(define-read-only (get-location (location-id uint))
  (map-get? monitored-locations location-id)
)

;; Get usage history
(define-read-only (get-usage-history (location-id uint) (date uint))
  (map-get? usage-history { location-id: location-id, date: date })
)
