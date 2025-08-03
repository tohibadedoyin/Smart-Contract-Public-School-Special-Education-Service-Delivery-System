;; IEP Tracking Contract
;; Manages Individualized Education Plans for students with disabilities

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-STUDENT-NOT-FOUND (err u101))
(define-constant ERR-IEP-NOT-FOUND (err u102))
(define-constant ERR-INVALID-INPUT (err u103))
(define-constant ERR-IEP-EXPIRED (err u104))
(define-constant ERR-ALREADY-EXISTS (err u105))

;; Data Variables
(define-data-var next-iep-id uint u1)

;; Data Maps
(define-map ieps
  { iep-id: uint }
  {
    student-id: uint,
    student-name: (string-ascii 100),
    services: (list 10 (string-ascii 200)),
    goals: (list 10 (string-ascii 300)),
    accommodations: (list 10 (string-ascii 200)),
    start-date: uint,
    end-date: uint,
    case-manager: principal,
    status: (string-ascii 20),
    created-at: uint,
    last-updated: uint
  }
)

(define-map student-ieps
  { student-id: uint }
  { current-iep-id: uint, iep-history: (list 10 uint) }
)

(define-map service-delivery
  { iep-id: uint, service-date: uint }
  {
    services-provided: (list 10 (string-ascii 200)),
    duration-minutes: uint,
    provider: principal,
    notes: (string-ascii 500),
    student-present: bool
  }
)

(define-map authorized-users
  { user: principal }
  { role: (string-ascii 20), permissions: (list 10 (string-ascii 50)) }
)

;; Authorization Functions
(define-private (is-authorized (user principal) (required-role (string-ascii 20)))
  (match (map-get? authorized-users { user: user })
    user-data (is-eq (get role user-data) required-role)
    false
  )
)

(define-public (add-authorized-user (user principal) (role (string-ascii 20)) (permissions (list 10 (string-ascii 50))))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (ok (map-set authorized-users { user: user } { role: role, permissions: permissions }))
  )
)

;; IEP Management Functions
(define-public (create-iep
  (student-id uint)
  (student-name (string-ascii 100))
  (services (list 10 (string-ascii 200)))
  (goals (list 10 (string-ascii 300)))
  (accommodations (list 10 (string-ascii 200)))
  (start-date uint)
  (end-date uint)
)
  (let (
    (iep-id (var-get next-iep-id))
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
  )
    (asserts! (or (is-authorized tx-sender "admin") (is-authorized tx-sender "case-manager")) ERR-NOT-AUTHORIZED)
    (asserts! (> (len student-name) u0) ERR-INVALID-INPUT)
    (asserts! (> end-date start-date) ERR-INVALID-INPUT)
    (asserts! (> end-date current-time) ERR-INVALID-INPUT)

    ;; Create the IEP
    (map-set ieps
      { iep-id: iep-id }
      {
        student-id: student-id,
        student-name: student-name,
        services: services,
        goals: goals,
        accommodations: accommodations,
        start-date: start-date,
        end-date: end-date,
        case-manager: tx-sender,
        status: "active",
        created-at: current-time,
        last-updated: current-time
      }
    )

    ;; Update student IEP mapping
    (match (map-get? student-ieps { student-id: student-id })
      existing-data
        (map-set student-ieps
          { student-id: student-id }
          {
            current-iep-id: iep-id,
            iep-history: (unwrap-panic (as-max-len? (append (get iep-history existing-data) iep-id) u10))
          }
        )
      (map-set student-ieps
        { student-id: student-id }
        { current-iep-id: iep-id, iep-history: (list iep-id) }
      )
    )

    (var-set next-iep-id (+ iep-id u1))
    (ok iep-id)
  )
)

(define-public (update-iep-status (iep-id uint) (new-status (string-ascii 20)))
  (let (
    (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
  )
    (asserts! (or (is-authorized tx-sender "admin") (is-authorized tx-sender "case-manager")) ERR-NOT-AUTHORIZED)
    (match (map-get? ieps { iep-id: iep-id })
      iep-data
        (begin
          (map-set ieps
            { iep-id: iep-id }
            (merge iep-data { status: new-status, last-updated: current-time })
          )
          (ok true)
        )
      ERR-IEP-NOT-FOUND
    )
  )
)

(define-public (record-service-delivery
  (iep-id uint)
  (service-date uint)
  (services-provided (list 10 (string-ascii 200)))
  (duration-minutes uint)
  (notes (string-ascii 500))
  (student-present bool)
)
  (begin
    (asserts! (or (is-authorized tx-sender "teacher") (is-authorized tx-sender "case-manager")) ERR-NOT-AUTHORIZED)
    (asserts! (is-some (map-get? ieps { iep-id: iep-id })) ERR-IEP-NOT-FOUND)
    (asserts! (> duration-minutes u0) ERR-INVALID-INPUT)

    (ok (map-set service-delivery
      { iep-id: iep-id, service-date: service-date }
      {
        services-provided: services-provided,
        duration-minutes: duration-minutes,
        provider: tx-sender,
        notes: notes,
        student-present: student-present
      }
    ))
  )
)

;; Read-only Functions
(define-read-only (get-iep (iep-id uint))
  (map-get? ieps { iep-id: iep-id })
)

(define-read-only (get-student-current-iep (student-id uint))
  (match (map-get? student-ieps { student-id: student-id })
    student-data (map-get? ieps { iep-id: (get current-iep-id student-data) })
    none
  )
)

(define-read-only (get-service-delivery (iep-id uint) (service-date uint))
  (map-get? service-delivery { iep-id: iep-id, service-date: service-date })
)

(define-read-only (is-iep-active (iep-id uint))
  (match (map-get? ieps { iep-id: iep-id })
    iep-data
      (let (
        (current-time (unwrap-panic (get-block-info? time (- block-height u1))))
      )
        (and
          (is-eq (get status iep-data) "active")
          (< current-time (get end-date iep-data))
        )
      )
    false
  )
)

(define-read-only (get-user-role (user principal))
  (match (map-get? authorized-users { user: user })
    user-data (some (get role user-data))
    none
  )
)
