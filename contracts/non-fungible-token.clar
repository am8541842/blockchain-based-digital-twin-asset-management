;; Non-Fungible Token Contract
;; A standalone NFT implementation for blockchain-based digital twin asset management
;; This contract manages unique tokens representing digital twin assets without external dependencies

;; ===== CONSTANTS =====
;; Error codes for different failure scenarios
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-TOKEN-NOT-FOUND (err u201))
(define-constant ERR-TOKEN-ALREADY-EXISTS (err u202))
(define-constant ERR-INVALID-TOKEN-ID (err u203))
(define-constant ERR-INVALID-METADATA (err u204))
(define-constant ERR-INSUFFICIENT-BALANCE (err u205))
(define-constant ERR-SAME-SENDER-RECIPIENT (err u206))
(define-constant ERR-TOKEN-BURNED (err u207))

;; Token status constants
(define-constant TOKEN-STATUS-ACTIVE u1)
(define-constant TOKEN-STATUS-BURNED u0)

;; Maximum supply limit to prevent overflow
(define-constant MAX-SUPPLY u1000000)

;; Contract deployer (can perform admin operations)
(define-constant CONTRACT-ADMIN tx-sender)

;; ===== DATA STRUCTURES =====
;; Main token metadata structure with comprehensive information
(define-map tokens
  uint ;; token-id
  {
    name: (string-utf8 256),
    description: (string-utf8 1024),
    image-uri: (string-utf8 512),
    creator: principal,
    creation-timestamp: uint,
    status: uint,
    attributes: (string-utf8 2048),
    metadata-hash: (string-ascii 64)
  }
)

;; Token ownership mapping
(define-map token-owners
  uint ;; token-id
  principal ;; owner
)

;; Owner to tokens mapping for efficient queries
(define-map owner-tokens
  principal ;; owner
  (list 500 uint) ;; list of owned token IDs
)

;; Token balance tracking per owner
(define-map token-balances
  principal ;; owner
  uint ;; balance count
)

;; Token approval for transfers (owner -> spender -> token-id -> approved)
(define-map token-approvals
  { owner: principal, spender: principal, token-id: uint }
  bool
)

;; Global approval for all tokens (owner -> operator -> approved)
(define-map operator-approvals
  { owner: principal, operator: principal }
  bool
)

;; ===== DATA VARIABLES =====
;; Next token ID to be minted (auto-incrementing)
(define-data-var next-token-id uint u1)

;; Total number of tokens minted (including burned)
(define-data-var total-minted uint u0)

;; Total number of active tokens (excluding burned)
(define-data-var total-supply uint u0)

;; Contract name and symbol for identification
(define-data-var contract-name (string-ascii 32) "DigitalTwinNFT")
(define-data-var contract-symbol (string-ascii 8) "DTNFT")

;; ===== PRIVATE FUNCTIONS =====
;; Validate token ID to ensure it exists and is valid
(define-private (is-valid-token-id (token-id uint))
  (and
    (> token-id u0)
    (< token-id (var-get next-token-id))
  )
)

;; Validate metadata fields for completeness and format
(define-private (is-valid-metadata (name (string-utf8 256)) (description (string-utf8 1024)))
  (and
    (> (len name) u0)
    (> (len description) u0)
    (<= (len name) u256)
    (<= (len description) u1024)
  )
)

;; Check if a principal is authorized to transfer a specific token
(define-private (is-authorized-transfer (token-id uint) (sender principal))
  (let
    (
      (owner (unwrap! (map-get? token-owners token-id) false))
    )
    (or
      ;; Owner can always transfer
      (is-eq sender owner)
      ;; Approved spender can transfer specific token
      (default-to false (map-get? token-approvals { owner: owner, spender: sender, token-id: token-id }))
      ;; Approved operator can transfer any token
      (default-to false (map-get? operator-approvals { owner: owner, operator: sender }))
    )
  )
)

;; Add token to owner's token list
(define-private (add-token-to-owner (owner principal) (token-id uint))
  (let
    (
      (current-tokens (default-to (list) (map-get? owner-tokens owner)))
      (current-balance (default-to u0 (map-get? token-balances owner)))
    )
    ;; Add token to owner's list
    (map-set owner-tokens owner (unwrap-panic (as-max-len? (append current-tokens token-id) u500)))
    ;; Update balance
    (map-set token-balances owner (+ current-balance u1))
  )
)

;; Remove token from owner's token list
(define-private (remove-token-from-owner (owner principal) (token-id uint))
  (let
    (
      (current-tokens (default-to (list) (map-get? owner-tokens owner)))
      (current-balance (default-to u0 (map-get? token-balances owner)))
      (filtered-tokens (filter token-id-not-equal current-tokens))
    )
    ;; Set the token ID for filtering
    (var-set current-filter-token token-id)
    ;; Update owner's token list
    (map-set owner-tokens owner filtered-tokens)
    ;; Update balance (prevent underflow)
    (if (> current-balance u0)
      (map-set token-balances owner (- current-balance u1))
      (map-set token-balances owner u0)
    )
  )
)

;; Helper function for filtering tokens
(define-private (token-id-not-equal (item uint))
  (not (is-eq item (var-get current-filter-token)))
)

;; Current token being filtered (used by filter function)
(define-data-var current-filter-token uint u0)

;; ===== PUBLIC FUNCTIONS =====
;; Mint a new NFT token with metadata
;; @param to: Recipient of the new token
;; @param name: Human-readable token name
;; @param description: Detailed token description
;; @param image-uri: URI pointing to token image
;; @param attributes: JSON string of token attributes
;; @param metadata-hash: Hash of additional metadata
(define-public (mint-token
    (to principal)
    (name (string-utf8 256))
    (description (string-utf8 1024))
    (image-uri (string-utf8 512))
    (attributes (string-utf8 2048))
    (metadata-hash (string-ascii 64))
  )
  (let
    (
      (token-id (var-get next-token-id))
      (current-supply (var-get total-supply))
    )
    ;; Check supply limit
    (asserts! (< current-supply MAX-SUPPLY) ERR-INSUFFICIENT-BALANCE)
    
    ;; Validate metadata
    (asserts! (is-valid-metadata name description) ERR-INVALID-METADATA)
    
    ;; Create token metadata
    (map-set tokens token-id
      {
        name: name,
        description: description,
        image-uri: image-uri,
        creator: tx-sender,
        creation-timestamp: block-height,
        status: TOKEN-STATUS-ACTIVE,
        attributes: attributes,
        metadata-hash: metadata-hash
      }
    )
    
    ;; Set ownership
    (map-set token-owners token-id to)
    
    ;; Add to owner's collection
    (add-token-to-owner to token-id)
    
    ;; Update counters
    (var-set next-token-id (+ token-id u1))
    (var-set total-minted (+ (var-get total-minted) u1))
    (var-set total-supply (+ current-supply u1))
    
    ;; Emit mint event
    (print {
      event: "token-minted",
      token-id: token-id,
      to: to,
      creator: tx-sender,
      name: name,
      timestamp: block-height
    })
    
    (ok token-id)
  )
)

;; Transfer token from one owner to another
;; @param token-id: ID of token to transfer
;; @param from: Current owner of the token
;; @param to: New owner of the token
(define-public (transfer-token (token-id uint) (from principal) (to principal))
  (let
    (
      (token-data (map-get? tokens token-id))
      (current-owner (map-get? token-owners token-id))
    )
    ;; Validate token exists
    (asserts! (is-some token-data) ERR-TOKEN-NOT-FOUND)
    (asserts! (is-some current-owner) ERR-TOKEN-NOT-FOUND)
    
    ;; Check token is not burned
    (asserts! (is-eq (get status (unwrap-panic token-data)) TOKEN-STATUS-ACTIVE) ERR-TOKEN-BURNED)
    
    ;; Validate current owner
    (asserts! (is-eq (unwrap-panic current-owner) from) ERR-NOT-AUTHORIZED)
    
    ;; Prevent self-transfer
    (asserts! (not (is-eq from to)) ERR-SAME-SENDER-RECIPIENT)
    
    ;; Check authorization
    (asserts! (is-authorized-transfer token-id tx-sender) ERR-NOT-AUTHORIZED)
    
    ;; Remove from current owner
    (remove-token-from-owner from token-id)
    
    ;; Add to new owner
    (add-token-to-owner to token-id)
    
    ;; Update ownership mapping
    (map-set token-owners token-id to)
    
    ;; Clear approvals for this token
    (map-delete token-approvals { owner: from, spender: tx-sender, token-id: token-id })
    
    ;; Emit transfer event
    (print {
      event: "token-transferred",
      token-id: token-id,
      from: from,
      to: to,
      operator: tx-sender,
      timestamp: block-height
    })
    
    (ok true)
  )
)

;; Burn a token (permanent removal from circulation)
;; @param token-id: ID of token to burn
(define-public (burn-token (token-id uint))
  (let
    (
      (token-data (map-get? tokens token-id))
      (current-owner (map-get? token-owners token-id))
    )
    ;; Validate token exists
    (asserts! (is-some token-data) ERR-TOKEN-NOT-FOUND)
    (asserts! (is-some current-owner) ERR-TOKEN-NOT-FOUND)
    
    ;; Check authorization (only owner or approved can burn)
    (asserts! (is-authorized-transfer token-id tx-sender) ERR-NOT-AUTHORIZED)
    
    (let
      (
        (owner (unwrap-panic current-owner))
        (token-info (unwrap-panic token-data))
      )
      ;; Check token is not already burned
      (asserts! (is-eq (get status token-info) TOKEN-STATUS-ACTIVE) ERR-TOKEN-BURNED)
      
      ;; Update token status to burned
      (map-set tokens token-id (merge token-info { status: TOKEN-STATUS-BURNED }))
      
      ;; Remove from owner's collection
      (remove-token-from-owner owner token-id)
      
      ;; Remove ownership mapping
      (map-delete token-owners token-id)
      
      ;; Update total supply
      (var-set total-supply (- (var-get total-supply) u1))
      
      ;; Emit burn event
      (print {
        event: "token-burned",
        token-id: token-id,
        owner: owner,
        burner: tx-sender,
        timestamp: block-height
      })
      
      (ok true)
    )
  )
)

;; Approve another principal to transfer a specific token
;; @param spender: Principal to approve
;; @param token-id: Token to approve for transfer
(define-public (approve-token (spender principal) (token-id uint))
  (let
    (
      (owner (unwrap! (map-get? token-owners token-id) ERR-TOKEN-NOT-FOUND))
    )
    ;; Only owner can approve
    (asserts! (is-eq tx-sender owner) ERR-NOT-AUTHORIZED)
    
    ;; Set approval
    (map-set token-approvals { owner: owner, spender: spender, token-id: token-id } true)
    
    ;; Emit approval event
    (print {
      event: "token-approved",
      owner: owner,
      spender: spender,
      token-id: token-id,
      timestamp: block-height
    })
    
    (ok true)
  )
)

;; Approve an operator for all tokens owned by sender
;; @param operator: Principal to approve as operator
;; @param approved: Whether to approve (true) or revoke (false)
(define-public (set-approval-for-all (operator principal) (approved bool))
  (begin
    ;; Set operator approval
    (map-set operator-approvals { owner: tx-sender, operator: operator } approved)
    
    ;; Emit approval event
    (print {
      event: "approval-for-all",
      owner: tx-sender,
      operator: operator,
      approved: approved,
      timestamp: block-height
    })
    
    (ok true)
  )
)

;; ===== READ-ONLY FUNCTIONS =====
;; Get detailed information about a specific token
;; @param token-id: Token to query
(define-read-only (get-token-metadata (token-id uint))
  (map-get? tokens token-id)
)

;; Get the owner of a specific token
;; @param token-id: Token to query ownership for
(define-read-only (get-token-owner (token-id uint))
  (map-get? token-owners token-id)
)

;; Get all tokens owned by a specific principal
;; @param owner: Principal to query tokens for
(define-read-only (get-tokens-by-owner (owner principal))
  (default-to (list) (map-get? owner-tokens owner))
)

;; Get the balance (number of tokens) owned by a principal
;; @param owner: Principal to query balance for
(define-read-only (get-balance (owner principal))
  (default-to u0 (map-get? token-balances owner))
)

;; Get the total number of active tokens in circulation
(define-read-only (get-total-supply)
  (var-get total-supply)
)

;; Get the total number of tokens ever minted
(define-read-only (get-total-minted)
  (var-get total-minted)
)

;; Get the next token ID that will be minted
(define-read-only (get-next-token-id)
  (var-get next-token-id)
)

;; Check if a token exists and is active
;; @param token-id: Token to check
(define-read-only (token-exists (token-id uint))
  (match (map-get? tokens token-id)
    token-data (is-eq (get status token-data) TOKEN-STATUS-ACTIVE)
    false
  )
)

;; Check if a spender is approved for a specific token
;; @param owner: Owner of the token
;; @param spender: Principal to check approval for
;; @param token-id: Token to check approval for
(define-read-only (is-approved-for-token (owner principal) (spender principal) (token-id uint))
  (default-to false (map-get? token-approvals { owner: owner, spender: spender, token-id: token-id }))
)

;; Check if an operator is approved for all tokens of an owner
;; @param owner: Owner of tokens
;; @param operator: Principal to check operator status for
(define-read-only (is-approved-for-all (owner principal) (operator principal))
  (default-to false (map-get? operator-approvals { owner: owner, operator: operator }))
)

;; Get contract information
(define-read-only (get-contract-info)
  {
    name: (var-get contract-name),
    symbol: (var-get contract-symbol),
    total-supply: (var-get total-supply),
    total-minted: (var-get total-minted),
    max-supply: MAX-SUPPLY
  }
)
