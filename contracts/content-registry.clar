;; Content Copyright Registry
;; Digital rights management protocol

(define-trait rights-token
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 10) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)

(define-constant REGISTRY_ADMIN tx-sender)
(define-constant ERR_NO_AUTHORITY (err u800))
(define-constant ERR_ZERO_BALANCE (err u801))
(define-constant ERR_AMOUNT_ZERO (err u802))
(define-constant ERR_REGISTRY_CLOSED (err u803))
(define-constant ERR_VERIFIER_DUPLICATE (err u804))
(define-constant ERR_VERIFIER_MISSING (err u805))
(define-constant ERR_OWNER_INVALID (err u806))
(define-constant ERR_REGISTRATION_DUPLICATE (err u807))

(define-fungible-token rights-certificate u60000000000000)

(define-data-var registry-title (string-ascii 32) "CopyrightToken")
(define-data-var registry-code (string-ascii 10) "COPY")
(define-data-var certificate-decimals uint u6)
(define-data-var registry-metadata (optional (string-utf8 256)) none)
(define-data-var registry-open bool true)

(define-map registry-verifiers principal bool)
(define-map content-registrations 
  { registration-id: (buff 32), content-type: uint }
  { 
    owner: principal,
    content-fingerprint: (buff 64),
    rights-allocated: uint,
    registration-block: uint,
    active: bool
  }
)

(define-map license-grants
  { license-id: (buff 32), content-type: uint }
  {
    licensee: principal,
    rights-granted: uint,
    grant-block: uint,
    validated: bool
  }
)

(define-data-var registration-sequence uint u0)

(define-private (is-valid-owner (addr principal))
  (not (is-eq addr (as-contract tx-sender)))
)

(define-read-only (get-name)
  (ok (var-get registry-title))
)

(define-read-only (get-symbol)
  (ok (var-get registry-code))
)

(define-read-only (get-decimals)
  (ok (var-get certificate-decimals))
)

(define-read-only (get-balance (owner principal))
  (ok (ft-get-balance rights-certificate owner))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply rights-certificate))
)

(define-read-only (get-token-uri)
  (ok (var-get registry-metadata))
)

(define-read-only (check-verifier (verifier principal))
  (default-to false (map-get? registry-verifiers verifier))
)

(define-read-only (registry-status)
  (ok (var-get registry-open))
)

(define-read-only (get-registration (registration-id (buff 32)) (content-type uint))
  (map-get? content-registrations { registration-id: registration-id, content-type: content-type })
)

(define-read-only (get-license (license-id (buff 32)) (content-type uint))
  (map-get? license-grants { license-id: license-id, content-type: content-type })
)

(define-public (transfer (certificates uint) (sender principal) (receiver principal) (note (optional (buff 34))))
  (begin
    (asserts! (or (is-eq tx-sender sender) (is-eq contract-caller sender)) ERR_NO_AUTHORITY)
    (asserts! (> certificates u0) ERR_AMOUNT_ZERO)
    (asserts! (is-valid-owner receiver) ERR_OWNER_INVALID)
    (try! (ft-transfer? rights-certificate certificates sender receiver))
    (match note data (print data) 0x)
    (ok true)
  )
)

(define-public (register-content (rights uint) (content-type uint) (fingerprint (buff 64)))
  (let
    (
      (seq (var-get registration-sequence))
      (reg-id (sha256 (concat 
                 (concat (unwrap-panic (to-consensus-buff? tx-sender)) 
                         (unwrap-panic (to-consensus-buff? rights))) 
                 (unwrap-panic (to-consensus-buff? seq)))))
    )
    (asserts! (var-get registry-open) ERR_REGISTRY_CLOSED)
    (asserts! (> rights u0) ERR_AMOUNT_ZERO)
    (asserts! (> content-type u0) ERR_AMOUNT_ZERO)
    (asserts! (> (len fingerprint) u0) ERR_OWNER_INVALID)
    (asserts! (is-none (map-get? content-registrations { registration-id: reg-id, content-type: content-type })) ERR_REGISTRATION_DUPLICATE)
    
    (try! (ft-burn? rights-certificate rights tx-sender))
    
    (map-set content-registrations
      { registration-id: reg-id, content-type: content-type }
      {
        owner: tx-sender,
        content-fingerprint: fingerprint,
        rights-allocated: rights,
        registration-block: block-height,
        active: true
      }
    )
    
    (var-set registration-sequence (+ seq u1))
    
    (print {
      event: "content-registered",
      reg-id: reg-id,
      owner: tx-sender,
      fingerprint: fingerprint,
      rights: rights,
      type: content-type
    })
    
    (ok reg-id)
  )
)

(define-public (grant-license (rights uint) (licensee principal) (content-type uint) (license-ref (buff 32)))
  (begin
    (asserts! (var-get registry-open) ERR_REGISTRY_CLOSED)
    (asserts! (check-verifier tx-sender) ERR_NO_AUTHORITY)
    (asserts! (> rights u0) ERR_AMOUNT_ZERO)
    (asserts! (is-valid-owner licensee) ERR_OWNER_INVALID)
    (asserts! (> content-type u0) ERR_AMOUNT_ZERO)
    (asserts! (> (len license-ref) u0) ERR_AMOUNT_ZERO)
    (asserts! (is-none (map-get? license-grants { license-id: license-ref, content-type: content-type })) ERR_REGISTRATION_DUPLICATE)
    
    (try! (ft-mint? rights-certificate rights licensee))
    
    (map-set license-grants
      { license-id: license-ref, content-type: content-type }
      {
        licensee: licensee,
        rights-granted: rights,
        grant-block: block-height,
        validated: true
      }
    )
    
    (print {
      event: "license-granted",
      license-id: license-ref,
      licensee: licensee,
      rights: rights,
      type: content-type
    })
    
    (ok true)
  )
)

(define-public (authorize-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_ADMIN) ERR_NO_AUTHORITY)
    (asserts! (is-valid-owner verifier) ERR_OWNER_INVALID)
    (ok (map-set registry-verifiers verifier true))
  )
)

(define-public (revoke-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_ADMIN) ERR_NO_AUTHORITY)
    (asserts! (is-valid-owner verifier) ERR_OWNER_INVALID)
    (ok (map-set registry-verifiers verifier false))
  )
)

(define-public (close-registry)
  (begin
    (asserts! (is-eq tx-sender REGISTRY_ADMIN) ERR_NO_AUTHORITY)
    (ok (var-set registry-open (not (var-get registry-open))))
  )
)

(define-public (set-registry-metadata (new-metadata (optional (string-utf8 256))))
  (begin
    (asserts! (is-eq tx-sender REGISTRY_ADMIN) ERR_NO_AUTHORITY)
    (match new-metadata
      data (var-set registry-metadata (some data))
      (var-set registry-metadata none)
    )
    (ok true)
  )
)

(begin
  (try! (ft-mint? rights-certificate u30000000000000 REGISTRY_ADMIN))
)