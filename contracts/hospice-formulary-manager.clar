;; Hospice Medication Formulary Manager
;; Manages medication inventory, emergency kits, and palliative drug authorization

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-insufficient-quantity (err u103))
(define-constant err-expired (err u104))
(define-constant err-not-authorized (err u105))
(define-constant err-kit-not-available (err u106))
(define-constant err-invalid-status (err u107))
(define-constant err-low-stock (err u108))

;; Data Variables
(define-data-var medication-counter uint u0)
(define-data-var kit-counter uint u0)
(define-data-var provider-counter uint u0)
(define-data-var administration-counter uint u0)

;; Data Maps

;; Medication Formulary
(define-map medications
    { medication-id: uint }
    {
        name: (string-ascii 100),
        generic-name: (string-ascii 100),
        controlled-substance: bool,
        dea-schedule: (optional (string-ascii 5)),
        dosage-form: (string-ascii 50),
        strength: (string-ascii 50),
        approved: bool,
        added-by: principal,
        added-date: uint
    }
)

;; Inventory Tracking
(define-map inventory
    { medication-id: uint, location: (string-ascii 100) }
    {
        quantity: uint,
        unit: (string-ascii 20),
        expiration-date: uint,
        lot-number: (string-ascii 50),
        last-updated: uint,
        reorder-level: uint,
        updated-by: principal
    }
)

;; Provider Authorization
(define-map providers
    { provider-id: uint }
    {
        name: (string-ascii 100),
        license-number: (string-ascii 50),
        license-state: (string-ascii 2),
        dea-number: (optional (string-ascii 20)),
        can-prescribe-controlled: bool,
        active: bool,
        registered-date: uint,
        registered-by: principal
    }
)

;; Emergency Kits
(define-map emergency-kits
    { kit-id: uint }
    {
        kit-type: (string-ascii 50),
        status: (string-ascii 20),
        created-date: uint,
        deployed-date: (optional uint),
        location: (optional (string-ascii 100)),
        patient-id: (optional (string-ascii 50)),
        expiration-date: uint,
        created-by: principal,
        deployed-by: (optional principal)
    }
)

;; Kit Contents
(define-map kit-contents
    { kit-id: uint, medication-id: uint }
    {
        quantity: uint,
        unit: (string-ascii 20),
        lot-number: (string-ascii 50),
        expiration-date: uint
    }
)

;; Medication Administration Records
(define-map administration-records
    { record-id: uint }
    {
        patient-id: (string-ascii 50),
        medication-id: uint,
        dose: (string-ascii 50),
        route: (string-ascii 50),
        administered-by: principal,
        provider-id: uint,
        administration-time: uint,
        indication: (string-ascii 200),
        from-kit: (optional uint)
    }
)

;; Standing Orders
(define-map standing-orders
    { order-id: uint }
    {
        medication-id: uint,
        indication: (string-ascii 200),
        dose-range: (string-ascii 100),
        frequency: (string-ascii 50),
        route: (string-ascii 50),
        approved-by: uint,
        approval-date: uint,
        expiration-date: uint,
        active: bool
    }
)

;; Provider-Principal mapping
(define-map provider-principals
    { principal-address: principal }
    { provider-id: uint }
)

;; Pharmacist authorization
(define-map pharmacists
    { pharmacist: principal }
    {
        name: (string-ascii 100),
        license-number: (string-ascii 50),
        active: bool,
        registered-date: uint
    }
)

;; Private Functions

(define-private (is-pharmacist (caller principal))
    (match (map-get? pharmacists { pharmacist: caller })
        pharm (get active pharm)
        false
    )
)

(define-private (is-provider (caller principal))
    (is-some (map-get? provider-principals { principal-address: caller }))
)

(define-private (get-provider-id (caller principal))
    (match (map-get? provider-principals { principal-address: caller })
        mapping (some (get provider-id mapping))
        none
    )
)

(define-private (check-expiration (expiration-date uint))
    (>= expiration-date block-height)
)

(define-private (check-inventory-level (medication-id uint) (location (string-ascii 100)))
    (match (map-get? inventory { medication-id: medication-id, location: location })
        inv (>= (get quantity inv) (get reorder-level inv))
        true
    )
)

;; Read-Only Functions

(define-read-only (get-medication-info (medication-id uint))
    (ok (map-get? medications { medication-id: medication-id }))
)

(define-read-only (check-inventory-level-public (medication-id uint) (location (string-ascii 100)))
    (ok (map-get? inventory { medication-id: medication-id, location: location }))
)

(define-read-only (get-provider-info (provider-id uint))
    (ok (map-get? providers { provider-id: provider-id }))
)

(define-read-only (get-kit-info (kit-id uint))
    (ok (map-get? emergency-kits { kit-id: kit-id }))
)

(define-read-only (get-kit-contents-info (kit-id uint) (medication-id uint))
    (ok (map-get? kit-contents { kit-id: kit-id, medication-id: medication-id }))
)

(define-read-only (get-administration-record (record-id uint))
    (ok (map-get? administration-records { record-id: record-id }))
)

(define-read-only (get-standing-order (order-id uint))
    (ok (map-get? standing-orders { order-id: order-id }))
)

(define-read-only (is-authorized-provider (provider-id uint))
    (match (map-get? providers { provider-id: provider-id })
        provider (ok (get active provider))
        (ok false)
    )
)

(define-read-only (get-medication-count)
    (ok (var-get medication-counter))
)

(define-read-only (get-kit-count)
    (ok (var-get kit-counter))
)

(define-read-only (get-provider-count)
    (ok (var-get provider-counter))
)

;; Public Functions

;; Register medication in formulary
(define-public (register-medication
    (name (string-ascii 100))
    (generic-name (string-ascii 100))
    (controlled-substance bool)
    (dea-schedule (optional (string-ascii 5)))
    (dosage-form (string-ascii 50))
    (strength (string-ascii 50)))
    
    (let
        (
            (new-med-id (+ (var-get medication-counter) u1))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-pharmacist tx-sender)) err-unauthorized)
        
        (map-set medications
            { medication-id: new-med-id }
            {
                name: name,
                generic-name: generic-name,
                controlled-substance: controlled-substance,
                dea-schedule: dea-schedule,
                dosage-form: dosage-form,
                strength: strength,
                approved: true,
                added-by: tx-sender,
                added-date: block-height
            }
        )
        (var-set medication-counter new-med-id)
        (ok new-med-id)
    )
)

;; Register pharmacist
(define-public (register-pharmacist
    (pharmacist principal)
    (name (string-ascii 100))
    (license-number (string-ascii 50)))
    
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set pharmacists
            { pharmacist: pharmacist }
            {
                name: name,
                license-number: license-number,
                active: true,
                registered-date: block-height
            }
        )
        (ok true)
    )
)

;; Register provider
(define-public (register-provider
    (provider-principal principal)
    (name (string-ascii 100))
    (license-number (string-ascii 50))
    (license-state (string-ascii 2))
    (dea-number (optional (string-ascii 20)))
    (can-prescribe-controlled bool))
    
    (let
        (
            (new-provider-id (+ (var-get provider-counter) u1))
        )
        (asserts! (or (is-eq tx-sender contract-owner) (is-pharmacist tx-sender)) err-unauthorized)
        
        (map-set providers
            { provider-id: new-provider-id }
            {
                name: name,
                license-number: license-number,
                license-state: license-state,
                dea-number: dea-number,
                can-prescribe-controlled: can-prescribe-controlled,
                active: true,
                registered-date: block-height,
                registered-by: tx-sender
            }
        )
        
        (map-set provider-principals
            { principal-address: provider-principal }
            { provider-id: new-provider-id }
        )
        
        (var-set provider-counter new-provider-id)
        (ok new-provider-id)
    )
)

;; Restock inventory
(define-public (restock-inventory
    (medication-id uint)
    (location (string-ascii 100))
    (quantity uint)
    (unit (string-ascii 20))
    (expiration-date uint)
    (lot-number (string-ascii 50))
    (reorder-level uint))
    
    (begin
        (asserts! (is-pharmacist tx-sender) err-unauthorized)
        (asserts! (is-some (map-get? medications { medication-id: medication-id })) err-not-found)
        
        (map-set inventory
            { medication-id: medication-id, location: location }
            {
                quantity: quantity,
                unit: unit,
                expiration-date: expiration-date,
                lot-number: lot-number,
                last-updated: block-height,
                reorder-level: reorder-level,
                updated-by: tx-sender
            }
        )
        (ok true)
    )
)

;; Create emergency kit
(define-public (create-emergency-kit
    (kit-type (string-ascii 50))
    (expiration-date uint))
    
    (let
        (
            (new-kit-id (+ (var-get kit-counter) u1))
        )
        (asserts! (is-pharmacist tx-sender) err-unauthorized)
        
        (map-set emergency-kits
            { kit-id: new-kit-id }
            {
                kit-type: kit-type,
                status: "ready",
                created-date: block-height,
                deployed-date: none,
                location: none,
                patient-id: none,
                expiration-date: expiration-date,
                created-by: tx-sender,
                deployed-by: none
            }
        )
        (var-set kit-counter new-kit-id)
        (ok new-kit-id)
    )
)

;; Add medication to kit
(define-public (add-medication-to-kit
    (kit-id uint)
    (medication-id uint)
    (quantity uint)
    (unit (string-ascii 20))
    (lot-number (string-ascii 50))
    (expiration-date uint))
    
    (let
        (
            (kit (unwrap! (map-get? emergency-kits { kit-id: kit-id }) err-not-found))
        )
        (asserts! (is-pharmacist tx-sender) err-unauthorized)
        (asserts! (is-eq (get status kit) "ready") err-invalid-status)
        
        (map-set kit-contents
            { kit-id: kit-id, medication-id: medication-id }
            {
                quantity: quantity,
                unit: unit,
                lot-number: lot-number,
                expiration-date: expiration-date
            }
        )
        (ok true)
    )
)

;; Deploy emergency kit
(define-public (deploy-kit
    (kit-id uint)
    (location (string-ascii 100))
    (patient-id (string-ascii 50)))
    
    (let
        (
            (kit (unwrap! (map-get? emergency-kits { kit-id: kit-id }) err-not-found))
        )
        (asserts! (or (is-pharmacist tx-sender) (is-provider tx-sender)) err-unauthorized)
        (asserts! (is-eq (get status kit) "ready") err-kit-not-available)
        
        (map-set emergency-kits
            { kit-id: kit-id }
            (merge kit {
                status: "deployed",
                deployed-date: (some block-height),
                location: (some location),
                patient-id: (some patient-id),
                deployed-by: (some tx-sender)
            })
        )
        (ok true)
    )
)

;; Deactivate/return kit
(define-public (deactivate-kit (kit-id uint))
    (let
        (
            (kit (unwrap! (map-get? emergency-kits { kit-id: kit-id }) err-not-found))
        )
        (asserts! (is-pharmacist tx-sender) err-unauthorized)
        
        (map-set emergency-kits
            { kit-id: kit-id }
            (merge kit { status: "returned" })
        )
        (ok true)
    )
)

;; Record medication administration
(define-public (record-administration
    (patient-id (string-ascii 50))
    (medication-id uint)
    (dose (string-ascii 50))
    (route (string-ascii 50))
    (indication (string-ascii 200))
    (from-kit (optional uint)))
    
    (let
        (
            (new-record-id (+ (var-get administration-counter) u1))
            (provider-id-opt (get-provider-id tx-sender))
        )
        (asserts! (is-provider tx-sender) err-not-authorized)
        (asserts! (is-some (map-get? medications { medication-id: medication-id })) err-not-found)
        
        (map-set administration-records
            { record-id: new-record-id }
            {
                patient-id: patient-id,
                medication-id: medication-id,
                dose: dose,
                route: route,
                administered-by: tx-sender,
                provider-id: (unwrap! provider-id-opt err-not-authorized),
                administration-time: block-height,
                indication: indication,
                from-kit: from-kit
            }
        )
        (var-set administration-counter new-record-id)
        (ok new-record-id)
    )
)

;; Approve standing order
(define-public (approve-standing-order
    (medication-id uint)
    (indication (string-ascii 200))
    (dose-range (string-ascii 100))
    (frequency (string-ascii 50))
    (route (string-ascii 50))
    (expiration-date uint))
    
    (let
        (
            (provider-id-opt (get-provider-id tx-sender))
            (order-id (+ u1 u1))
        )
        (asserts! (is-provider tx-sender) err-not-authorized)
        (asserts! (is-some (map-get? medications { medication-id: medication-id })) err-not-found)
        
        (map-set standing-orders
            { order-id: order-id }
            {
                medication-id: medication-id,
                indication: indication,
                dose-range: dose-range,
                frequency: frequency,
                route: route,
                approved-by: (unwrap! provider-id-opt err-not-authorized),
                approval-date: block-height,
                expiration-date: expiration-date,
                active: true
            }
        )
        (ok order-id)
    )
)

;; Update inventory after administration
(define-public (reduce-inventory
    (medication-id uint)
    (location (string-ascii 100))
    (quantity-used uint))
    
    (let
        (
            (current-inv (unwrap! (map-get? inventory { medication-id: medication-id, location: location }) err-not-found))
        )
        (asserts! (is-pharmacist tx-sender) err-unauthorized)
        (asserts! (>= (get quantity current-inv) quantity-used) err-insufficient-quantity)
        
        (map-set inventory
            { medication-id: medication-id, location: location }
            (merge current-inv {
                quantity: (- (get quantity current-inv) quantity-used),
                last-updated: block-height,
                updated-by: tx-sender
            })
        )
        (ok true)
    )
)

;; Deactivate provider
(define-public (deactivate-provider (provider-id uint))
    (let
        (
            (provider (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
        )
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        
        (map-set providers
            { provider-id: provider-id }
            (merge provider { active: false })
        )
        (ok true)
    )
)

;; Check for expiring medications
(define-read-only (check-expiration-alert (medication-id uint) (location (string-ascii 100)))
    (match (map-get? inventory { medication-id: medication-id, location: location })
        inv (ok {
            expires-soon: (< (get expiration-date inv) (+ block-height u4320)),
            expired: (< (get expiration-date inv) block-height),
            expiration-date: (get expiration-date inv)
        })
        err-not-found
    )
)

