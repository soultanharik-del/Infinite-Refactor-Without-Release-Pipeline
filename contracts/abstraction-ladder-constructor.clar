;; Abstraction Ladder Constructor
;; Manages the creation and tracking of abstraction layers in codebases
;; Maintains transparency to original implementations

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-LAYER-NOT-FOUND (err u201))
(define-constant ERR-INVALID-LAYER (err u202))
(define-constant ERR-ALREADY-EXISTS (err u203))
(define-constant ERR-INVALID-DEPTH (err u204))
(define-constant ERR-SYSTEM-NOT-FOUND (err u205))
(define-constant ERR-DEPENDENCY-NOT-FOUND (err u206))

;; Layer types
(define-constant LAYER-INTERFACE u1)
(define-constant LAYER-ADAPTER u2)
(define-constant LAYER-FACADE u3)
(define-constant LAYER-WRAPPER u4)

;; Data Variables
(define-data-var layer-counter uint u0)
(define-data-var system-counter uint u0)
(define-data-var dependency-counter uint u0)

;; Data Maps
(define-map systems
  { system-id: uint }
  {
    name: (string-ascii 100),
    owner: principal,
    description: (string-ascii 500),
    created-at: uint,
    layer-count: uint
  }
)

(define-map layers
  { layer-id: uint }
  {
    system-id: uint,
    layer-type: uint,
    name: (string-ascii 100),
    depth: uint,
    parent-layer: (optional uint),
    created-at: uint,
    created-by: principal,
    is-transparent: bool
  }
)

(define-map dependencies
  { dependency-id: uint }
  {
    from-layer: uint,
    to-layer: uint,
    dependency-type: (string-ascii 50),
    created-at: uint
  }
)

(define-map system-layers
  { system-id: uint, layer-index: uint }
  { layer-id: uint }
)

(define-map layer-dependencies
  { layer-id: uint, dependency-index: uint }
  { dependency-id: uint }
)

(define-map layer-dependency-count
  { layer-id: uint }
  { count: uint }
)

;; Read-only functions
(define-read-only (get-system (system-id uint))
  (map-get? systems { system-id: system-id })
)

(define-read-only (get-layer (layer-id uint))
  (map-get? layers { layer-id: layer-id })
)

(define-read-only (get-dependency (dependency-id uint))
  (map-get? dependencies { dependency-id: dependency-id })
)

(define-read-only (get-system-layer (system-id uint) (layer-index uint))
  (map-get? system-layers 
    { system-id: system-id, layer-index: layer-index }
  )
)

(define-read-only (get-layer-dependency-count (layer-id uint))
  (default-to { count: u0 }
    (map-get? layer-dependency-count { layer-id: layer-id })
  )
)

(define-read-only (get-layer-dependency (layer-id uint) (dependency-index uint))
  (map-get? layer-dependencies 
    { layer-id: layer-id, dependency-index: dependency-index }
  )
)

(define-read-only (get-layer-type-name (layer-type uint))
  (if (is-eq layer-type LAYER-INTERFACE)
    (some "Interface")
    (if (is-eq layer-type LAYER-ADAPTER)
      (some "Adapter")
      (if (is-eq layer-type LAYER-FACADE)
        (some "Facade")
        (if (is-eq layer-type LAYER-WRAPPER)
          (some "Wrapper")
          none
        )
      )
    )
  )
)

(define-read-only (is-valid-layer-type (layer-type uint))
  (or 
    (is-eq layer-type LAYER-INTERFACE)
    (or
      (is-eq layer-type LAYER-ADAPTER)
      (or
        (is-eq layer-type LAYER-FACADE)
        (is-eq layer-type LAYER-WRAPPER)
      )
    )
  )
)

(define-read-only (calculate-effective-depth (parent-layer (optional uint)))
  (match parent-layer
    parent-id
      (match (get-layer parent-id)
        parent-data (+ (get depth parent-data) u1)
        u1
      )
    u1
  )
)

;; Public functions
(define-public (register-system 
  (name (string-ascii 100)) 
  (description (string-ascii 500))
)
  (let
    (
      (system-id (+ (var-get system-counter) u1))
    )
    (map-set systems
      { system-id: system-id }
      {
        name: name,
        owner: tx-sender,
        description: description,
        created-at: stacks-block-height,
        layer-count: u0
      }
    )
    (var-set system-counter system-id)
    (ok system-id)
  )
)

(define-public (add-layer
  (system-id uint)
  (layer-type uint)
  (name (string-ascii 100))
  (parent-layer (optional uint))
  (is-transparent bool)
)
  (let
    (
      (system (unwrap! (get-system system-id) ERR-SYSTEM-NOT-FOUND))
      (layer-id (+ (var-get layer-counter) u1))
      (depth (calculate-effective-depth parent-layer))
      (current-layer-count (get layer-count system))
    )
    (asserts! (is-eq tx-sender (get owner system)) ERR-NOT-AUTHORIZED)
    (asserts! (is-valid-layer-type layer-type) ERR-INVALID-LAYER)
    
    ;; Validate parent layer exists if specified
    (match parent-layer
      parent-id (asserts! (is-some (get-layer parent-id)) ERR-LAYER-NOT-FOUND)
      true
    )
    
    ;; Create layer
    (map-set layers
      { layer-id: layer-id }
      {
        system-id: system-id,
        layer-type: layer-type,
        name: name,
        depth: depth,
        parent-layer: parent-layer,
        created-at: stacks-block-height,
        created-by: tx-sender,
        is-transparent: is-transparent
      }
    )
    
    ;; Add to system layers
    (map-set system-layers
      { system-id: system-id, layer-index: current-layer-count }
      { layer-id: layer-id }
    )
    
    ;; Update system layer count
    (map-set systems
      { system-id: system-id }
      (merge system { layer-count: (+ current-layer-count u1) })
    )
    
    (var-set layer-counter layer-id)
    (ok layer-id)
  )
)

(define-public (add-dependency
  (from-layer uint)
  (to-layer uint)
  (dependency-type (string-ascii 50))
)
  (let
    (
      (from-layer-data (unwrap! (get-layer from-layer) ERR-LAYER-NOT-FOUND))
      (to-layer-data (unwrap! (get-layer to-layer) ERR-LAYER-NOT-FOUND))
      (system (unwrap! (get-system (get system-id from-layer-data)) ERR-SYSTEM-NOT-FOUND))
      (dependency-id (+ (var-get dependency-counter) u1))
      (dep-count (get count (get-layer-dependency-count from-layer)))
    )
    (asserts! (is-eq tx-sender (get owner system)) ERR-NOT-AUTHORIZED)
    (asserts! 
      (is-eq (get system-id from-layer-data) (get system-id to-layer-data))
      ERR-INVALID-LAYER
    )
    
    ;; Create dependency
    (map-set dependencies
      { dependency-id: dependency-id }
      {
        from-layer: from-layer,
        to-layer: to-layer,
        dependency-type: dependency-type,
        created-at: stacks-block-height
      }
    )
    
    ;; Add to layer dependencies
    (map-set layer-dependencies
      { layer-id: from-layer, dependency-index: dep-count }
      { dependency-id: dependency-id }
    )
    
    ;; Update dependency count
    (map-set layer-dependency-count
      { layer-id: from-layer }
      { count: (+ dep-count u1) }
    )
    
    (var-set dependency-counter dependency-id)
    (ok dependency-id)
  )
)

(define-public (toggle-layer-transparency (layer-id uint))
  (let
    (
      (layer (unwrap! (get-layer layer-id) ERR-LAYER-NOT-FOUND))
      (system (unwrap! (get-system (get system-id layer)) ERR-SYSTEM-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (get owner system)) ERR-NOT-AUTHORIZED)
    (map-set layers
      { layer-id: layer-id }
      (merge layer { is-transparent: (not (get is-transparent layer)) })
    )
    (ok true)
  )
)

(define-public (add-wrapper-layer
  (system-id uint)
  (name (string-ascii 100))
  (parent-layer (optional uint))
)
  (add-layer system-id LAYER-WRAPPER name parent-layer true)
)

(define-public (add-facade-layer
  (system-id uint)
  (name (string-ascii 100))
  (parent-layer (optional uint))
)
  (add-layer system-id LAYER-FACADE name parent-layer true)
)

;; title: abstraction-ladder-constructor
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

