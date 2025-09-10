;; Digital Asset Registry Contract
;; A comprehensive blockchain-based digital twin asset management system
;; This contract manages the lifecycle of digital twin assets with secure ownership tracking

;; ===== CONSTANTS =====
;; Error codes for different failure scenarios
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ASSET-NOT-FOUND (err u101))
(define-constant ERR-ASSET-ALREADY-EXISTS (err u102))
(define-constant ERR-ASSET-DEACTIVATED (err u103))
(define-constant ERR-INVALID-ASSET-ID (err u104))
(define-constant ERR-INVALID-METADATA (err u105))

;; Asset status constants
(define-constant STATUS-ACTIVE u1)
(define-constant STATUS-DEACTIVATED u0)

;; Contract deployer (admin) for privileged operations
(define-constant CONTRACT-ADMIN tx-sender)

;; ===== DATA STRUCTURES =====
;; Asset metadata structure containing comprehensive asset information
(define-map assets
  { asset-id: (string-ascii 64), owner: principal }
  {
    name: (string-utf8 256),
    description: (string-utf8 1024),
    asset-type: (string-ascii 32),
    creation-timestamp: uint,
    last-updated: uint,
    status: uint,
    version: uint,
    metadata-hash: (string-ascii 64),
    properties: (string-utf8 2048)
  }
)

;; Asset ownership tracking for efficient owner-based queries
(define-map asset-owners
  principal
  (list 100 (string-ascii 64))
)

;; Asset counter for generating unique sequential IDs
(define-data-var next-asset-id uint u1)

;; Total number of active assets in the registry
(define-data-var total-assets uint u0)

;; ===== PRIVATE FUNCTIONS =====
;; Generate a unique asset ID based on counter only
(define-private (generate-asset-id (owner principal))
  (let
    (
      (current-id (var-get next-asset-id))
      (asset-id (concat "asset-" (int-to-ascii current-id)))
    )
    ;; Increment the asset ID counter
    (var-set next-asset-id (+ current-id u1))
    asset-id
  )
)

;; Validate asset ID format and length
(define-private (is-valid-asset-id (asset-id (string-ascii 64)))
  (and
    (> (len asset-id) u0)
    (<= (len asset-id) u64)
  )
)

;; Validate metadata fields for completeness and format
(define-private (is-valid-metadata (name (string-utf8 256)) (description (string-utf8 1024)) (asset-type (string-ascii 32)))
  (and
    (> (len name) u0)
    (> (len description) u0)
    (> (len asset-type) u0)
    (<= (len name) u256)
    (<= (len description) u1024)
    (<= (len asset-type) u32)
  )
)

;; Add asset ID to owner's asset list
(define-private (add-asset-to-owner (owner principal) (asset-id (string-ascii 64)))
  (let
    (
      (current-assets (default-to (list) (map-get? asset-owners owner)))
    )
    (map-set asset-owners owner (unwrap-panic (as-max-len? (append current-assets asset-id) u100)))
  )
)

;; Remove asset ID from owner's asset list
(define-private (remove-asset-from-owner (owner principal) (asset-id (string-ascii 64)))
  (let
    (
      (current-assets (default-to (list) (map-get? asset-owners owner)))
    )
    (map-set asset-owners owner (filter asset-not-equal current-assets))
  )
)

;; Helper function for filtering assets
(define-private (asset-not-equal (item (string-ascii 64)))
  (not (is-eq item (var-get current-filter-asset)))
)

;; Current asset being filtered (used by filter function)
(define-data-var current-filter-asset (string-ascii 64) "")

;; ===== PUBLIC FUNCTIONS =====
;; Register a new digital twin asset in the registry
;; @param name: Human-readable asset name
;; @param description: Detailed asset description
;; @param asset-type: Category/type of the asset
;; @param metadata-hash: Hash of additional metadata stored off-chain
;; @param properties: JSON string of additional asset properties
(define-public (register-asset
    (name (string-utf8 256))
    (description (string-utf8 1024))
    (asset-type (string-ascii 32))
    (metadata-hash (string-ascii 64))
    (properties (string-utf8 2048))
  )
  (let
    (
      (owner tx-sender)
      (asset-id (generate-asset-id owner))
      (timestamp block-height)
    )
    ;; Validate metadata fields
    (asserts! (is-valid-metadata name description asset-type) ERR-INVALID-METADATA)
    
    ;; Check if asset already exists (should never happen with generated IDs)
    (asserts! (is-none (map-get? assets { asset-id: asset-id, owner: owner })) ERR-ASSET-ALREADY-EXISTS)
    
    ;; Create the asset record
    (map-set assets
      { asset-id: asset-id, owner: owner }
      {
        name: name,
        description: description,
        asset-type: asset-type,
        creation-timestamp: timestamp,
        last-updated: timestamp,
        status: STATUS-ACTIVE,
        version: u1,
        metadata-hash: metadata-hash,
        properties: properties
      }
    )
    
    ;; Add asset to owner's list
    (add-asset-to-owner owner asset-id)
    
    ;; Update total asset counter
    (var-set total-assets (+ (var-get total-assets) u1))
    
    ;; Emit registration event for off-chain monitoring
    (print {
      event: "asset-registered",
      asset-id: asset-id,
      owner: owner,
      name: name,
      asset-type: asset-type,
      timestamp: timestamp
    })
    
    ;; Return the generated asset ID
    (ok asset-id)
  )
)

;; Update metadata of an existing asset (only by owner)
;; @param asset-id: Unique identifier of the asset
;; @param name: Updated asset name
;; @param description: Updated description
;; @param properties: Updated properties JSON string
(define-public (update-asset-metadata
    (asset-id (string-ascii 64))
    (name (string-utf8 256))
    (description (string-utf8 1024))
    (properties (string-utf8 2048))
  )
  (let
    (
      (owner tx-sender)
      (asset-key { asset-id: asset-id, owner: owner })
      (existing-asset (map-get? assets asset-key))
    )
    ;; Validate asset ID format
    (asserts! (is-valid-asset-id asset-id) ERR-INVALID-ASSET-ID)
    
    ;; Check if asset exists
    (asserts! (is-some existing-asset) ERR-ASSET-NOT-FOUND)
    
    (let
      (
        (asset-data (unwrap-panic existing-asset))
      )
      ;; Check if asset is active
      (asserts! (is-eq (get status asset-data) STATUS-ACTIVE) ERR-ASSET-DEACTIVATED)
      
      ;; Validate new metadata
      (asserts! (and (> (len name) u0) (> (len description) u0)) ERR-INVALID-METADATA)
      
      ;; Update the asset with new metadata
      (map-set assets
        asset-key
        (merge asset-data {
          name: name,
          description: description,
          properties: properties,
          last-updated: block-height,
          version: (+ (get version asset-data) u1)
        })
      )
      
      ;; Emit update event
      (print {
        event: "asset-updated",
        asset-id: asset-id,
        owner: owner,
        version: (+ (get version asset-data) u1),
        timestamp: block-height
      })
      
      (ok true)
    )
  )
)

;; Deactivate an asset (soft delete, only by owner or admin)
;; @param asset-id: Unique identifier of the asset
(define-public (deactivate-asset (asset-id (string-ascii 64)))
  (let
    (
      (caller tx-sender)
      (asset-key { asset-id: asset-id, owner: caller })
      (existing-asset (map-get? assets asset-key))
    )
    ;; Validate asset ID
    (asserts! (is-valid-asset-id asset-id) ERR-INVALID-ASSET-ID)
    
    ;; Check if asset exists
    (asserts! (is-some existing-asset) ERR-ASSET-NOT-FOUND)
    
    (let
      (
        (asset-data (unwrap-panic existing-asset))
      )
      ;; Check if asset is already deactivated
      (asserts! (is-eq (get status asset-data) STATUS-ACTIVE) ERR-ASSET-DEACTIVATED)
      
      ;; Update asset status to deactivated
      (map-set assets
        asset-key
        (merge asset-data {
          status: STATUS-DEACTIVATED,
          last-updated: block-height
        })
      )
      
      ;; Remove from owner's active asset list
      (var-set current-filter-asset asset-id)
      (remove-asset-from-owner caller asset-id)
      
      ;; Decrease total asset counter
      (var-set total-assets (- (var-get total-assets) u1))
      
      ;; Emit deactivation event
      (print {
        event: "asset-deactivated",
        asset-id: asset-id,
        owner: caller,
        timestamp: block-height
      })
      
      (ok true)
    )
  )
)

;; ===== READ-ONLY FUNCTIONS =====
;; Get detailed information about a specific asset
;; @param asset-id: Unique identifier of the asset
;; @param owner: Principal who owns the asset
(define-read-only (get-asset (asset-id (string-ascii 64)) (owner principal))
  (map-get? assets { asset-id: asset-id, owner: owner })
)

;; Get list of all assets owned by a specific principal
;; @param owner: Principal to query assets for
(define-read-only (get-assets-by-owner (owner principal))
  (default-to (list) (map-get? asset-owners owner))
)

;; Get the total number of active assets in the registry
(define-read-only (get-total-assets)
  (var-get total-assets)
)

;; Get the next asset ID that will be generated
(define-read-only (get-next-asset-id)
  (var-get next-asset-id)
)

;; Check if a specific asset exists and is active
;; @param asset-id: Unique identifier to check
;; @param owner: Owner of the asset
(define-read-only (asset-exists (asset-id (string-ascii 64)) (owner principal))
  (match (map-get? assets { asset-id: asset-id, owner: owner })
    asset-data (is-eq (get status asset-data) STATUS-ACTIVE)
    false
  )
)

;; Get asset status (active/deactivated)
;; @param asset-id: Unique identifier of the asset
;; @param owner: Owner of the asset
(define-read-only (get-asset-status (asset-id (string-ascii 64)) (owner principal))
  (match (map-get? assets { asset-id: asset-id, owner: owner })
    asset-data (some (get status asset-data))
    none
  )
)
