;; Tax Transparency Smart Contract
;; This contract provides on-chain visualization and tracking of government tax collection and spending

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-unauthorized (err u101))
(define-constant err-invalid-amount (err u102))
(define-constant err-invalid-percentage (err u103))
(define-constant err-department-not-found (err u104))
(define-constant err-period-not-found (err u105))
(define-constant err-expenditure-not-found (err u106))
(define-constant err-already-exists (err u107))
(define-constant err-invalid-period (err u108))
(define-constant err-insufficient-allocation (err u109))

;; Department categories
(define-constant dept-healthcare u1)
(define-constant dept-education u2)
(define-constant dept-infrastructure u3)
(define-constant dept-defense u4)
(define-constant dept-social-services u5)
(define-constant dept-environment u6)
(define-constant dept-public-safety u7)
(define-constant dept-administration u8)

;; Data Variables
(define-data-var expenditure-counter uint u0)
(define-data-var total-collected-all-time uint u0)
(define-data-var total-spent-all-time uint u0)
(define-data-var current-fiscal-period uint u0)

;; Data Maps

;; Track authorized government officials who can record transactions
(define-map authorized-officials principal bool)

;; Store tax collection data per fiscal period
(define-map tax-collections
  { period: uint }
  {
    total-collected: uint,
    collection-count: uint,
    timestamp: uint
  }
)

;; Track individual taxpayer contributions
(define-map taxpayer-contributions
  { taxpayer: principal, period: uint }
  {
    amount: uint,
    timestamp: uint
  }
)

;; Budget allocation percentages per department (stored as basis points: 10000 = 100%)
(define-map budget-allocations
  { department-id: uint, period: uint }
  {
    allocation-percentage: uint,
    allocated-amount: uint,
    spent-amount: uint
  }
)

;; Detailed expenditure records
(define-map expenditures
  { expenditure-id: uint }
  {
    department-id: uint,
    amount: uint,
    description: (string-ascii 256),
    project-name: (string-ascii 128),
    official: principal,
    timestamp: uint,
    period: uint
  }
)

;; Running totals per department
(define-map department-totals
  { department-id: uint }
  { total-spent: uint, transaction-count: uint }
)

;; Department metadata
(define-map department-info
  { department-id: uint }
  { name: (string-ascii 64), active: bool }
)

;; Period metadata
(define-map period-info
  { period: uint }
  {
    start-time: uint,
    end-time: uint,
    closed: bool
  }
)

;; Private Functions

;; Check if caller is the contract owner
(define-private (is-owner)
  (is-eq tx-sender contract-owner)
)

;; Check if caller is an authorized official
(define-private (is-authorized)
  (default-to false (map-get? authorized-officials tx-sender))
)

;; Validate department ID
(define-private (is-valid-department (dept-id uint))
  (and (>= dept-id u1) (<= dept-id u8))
)

;; Initialize department totals if not exists
(define-private (init-department-total (dept-id uint))
  (match (map-get? department-totals { department-id: dept-id })
    existing true
    (map-set department-totals
      { department-id: dept-id }
      { total-spent: u0, transaction-count: u0 }
    )
  )
)

;; Public Functions - Administrative

;; Add an authorized official who can record transactions
(define-public (add-authorized-official (official principal))
  (begin
    (asserts! (is-owner) err-owner-only)
    (ok (map-set authorized-officials official true))
  )
)

;; Remove an authorized official
(define-public (remove-authorized-official (official principal))
  (begin
    (asserts! (is-owner) err-owner-only)
    (ok (map-delete authorized-officials official))
  )
)

;; Initialize a new fiscal period
(define-public (create-fiscal-period (period uint) (start-time uint) (end-time uint))
  (begin
    (asserts! (is-owner) err-owner-only)
    (asserts! (> end-time start-time) err-invalid-period)
    (asserts! (is-none (map-get? period-info { period: period })) err-already-exists)
    (map-set period-info
      { period: period }
      {
        start-time: start-time,
        end-time: end-time,
        closed: false
      }
    )
    (var-set current-fiscal-period period)
    (ok true)
  )
)

;; Close a fiscal period
(define-public (close-fiscal-period (period uint))
  (let
    (
      (period-data (unwrap! (map-get? period-info { period: period }) err-period-not-found))
    )
    (asserts! (is-owner) err-owner-only)
    (map-set period-info
      { period: period }
      (merge period-data { closed: true })
    )
    (ok true)
  )
)

;; Set budget allocation for a department in a specific period
(define-public (set-budget-allocation (department-id uint) (period uint) (percentage uint))
  (begin
    (asserts! (or (is-owner) (is-authorized)) err-unauthorized)
    (asserts! (is-valid-department department-id) err-department-not-found)
    (asserts! (<= percentage u10000) err-invalid-percentage)
    (init-department-total department-id)
    (map-set budget-allocations
      { department-id: department-id, period: period }
      {
        allocation-percentage: percentage,
        allocated-amount: u0,
        spent-amount: u0
      }
    )
    (ok true)
  )
)

;; Register department metadata
(define-public (register-department (department-id uint) (name (string-ascii 64)))
  (begin
    (asserts! (is-owner) err-owner-only)
    (asserts! (is-valid-department department-id) err-department-not-found)
    (map-set department-info
      { department-id: department-id }
      { name: name, active: true }
    )
    (ok true)
  )
)

;; Public Functions - Operational

;; Record tax collection for a specific period
(define-public (record-tax-collection (period uint) (amount uint) (taxpayer principal))
  (let
    (
      (current-collection (default-to
        { total-collected: u0, collection-count: u0, timestamp: u0 }
        (map-get? tax-collections { period: period })
      ))
      (new-total (+ (get total-collected current-collection) amount))
      (new-count (+ (get collection-count current-collection) u1))
    )
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (> amount u0) err-invalid-amount)
    (map-set tax-collections
      { period: period }
      {
        total-collected: new-total,
        collection-count: new-count,
        timestamp: stacks-block-height
      }
    )
    (map-set taxpayer-contributions
      { taxpayer: taxpayer, period: period }
      {
        amount: amount,
        timestamp: stacks-block-height
      }
    )
    (var-set total-collected-all-time (+ (var-get total-collected-all-time) amount))
    (ok new-total)
  )
)

;; Calculate and update allocated amounts based on total collected
(define-public (calculate-allocations (period uint))
  (let
    (
      (collection-data (unwrap! (map-get? tax-collections { period: period }) err-period-not-found))
      (total (get total-collected collection-data))
    )
    (asserts! (is-authorized) err-unauthorized)
    (map-set budget-allocations
      { department-id: dept-healthcare, period: period }
      (merge
        (default-to { allocation-percentage: u0, allocated-amount: u0, spent-amount: u0 }
          (map-get? budget-allocations { department-id: dept-healthcare, period: period }))
        { allocated-amount: (/ (* total (default-to u0 (get allocation-percentage
          (map-get? budget-allocations { department-id: dept-healthcare, period: period })))) u10000) }
      )
    )
    (ok total)
  )
)

;; Log a spending transaction
(define-public (log-expenditure
    (department-id uint)
    (amount uint)
    (description (string-ascii 256))
    (project-name (string-ascii 128))
    (period uint)
  )
  (let
    (
      (expenditure-id (+ (var-get expenditure-counter) u1))
      (dept-total (default-to
        { total-spent: u0, transaction-count: u0 }
        (map-get? department-totals { department-id: department-id })
      ))
      (allocation (unwrap! (map-get? budget-allocations { department-id: department-id, period: period })
        err-department-not-found))
    )
    (asserts! (is-authorized) err-unauthorized)
    (asserts! (is-valid-department department-id) err-department-not-found)
    (asserts! (> amount u0) err-invalid-amount)
    (map-set expenditures
      { expenditure-id: expenditure-id }
      {
        department-id: department-id,
        amount: amount,
        description: description,
        project-name: project-name,
        official: tx-sender,
        timestamp: stacks-block-height,
        period: period
      }
    )
    (map-set department-totals
      { department-id: department-id }
      {
        total-spent: (+ (get total-spent dept-total) amount),
        transaction-count: (+ (get transaction-count dept-total) u1)
      }
    )
    (map-set budget-allocations
      { department-id: department-id, period: period }
      (merge allocation { spent-amount: (+ (get spent-amount allocation) amount) })
    )
    (var-set expenditure-counter expenditure-id)
    (var-set total-spent-all-time (+ (var-get total-spent-all-time) amount))
    (ok expenditure-id)
  )
)

;; Read-only Functions - Queries

;; Get total tax collected for a specific period
(define-read-only (get-total-collected (period uint))
  (ok (map-get? tax-collections { period: period }))
)

;; Get taxpayer contribution for a specific period
(define-read-only (get-taxpayer-contribution (taxpayer principal) (period uint))
  (ok (map-get? taxpayer-contributions { taxpayer: taxpayer, period: period }))
)

;; Get budget allocation for department in period
(define-read-only (get-allocation-info (department-id uint) (period uint))
  (ok (map-get? budget-allocations { department-id: department-id, period: period }))
)

;; Get total spending for a department
(define-read-only (get-department-spending (department-id uint))
  (ok (map-get? department-totals { department-id: department-id }))
)

;; Get specific expenditure details
(define-read-only (get-expenditure-details (expenditure-id uint))
  (ok (map-get? expenditures { expenditure-id: expenditure-id }))
)

;; Get department information
(define-read-only (get-department-info (department-id uint))
  (ok (map-get? department-info { department-id: department-id }))
)

;; Get period information
(define-read-only (get-period-info (period uint))
  (ok (map-get? period-info { period: period }))
)

;; Get current fiscal period
(define-read-only (get-current-period)
  (ok (var-get current-fiscal-period))
)

;; Get total collected across all time
(define-read-only (get-all-time-collected)
  (ok (var-get total-collected-all-time))
)

;; Get total spent across all time
(define-read-only (get-all-time-spent)
  (ok (var-get total-spent-all-time))
)

;; Get total number of expenditures
(define-read-only (get-total-expenditures)
  (ok (var-get expenditure-counter))
)

;; Check if principal is authorized
(define-read-only (check-authorization (official principal))
  (ok (default-to false (map-get? authorized-officials official)))
)

;; Calculate remaining budget for department in period
(define-read-only (get-remaining-budget (department-id uint) (period uint))
  (match (map-get? budget-allocations { department-id: department-id, period: period })
    allocation (ok (- (get allocated-amount allocation) (get spent-amount allocation)))
    err-department-not-found
  )
)

;; Get allocation percentage
(define-read-only (get-allocation-percentage (department-id uint) (period uint))
  (match (map-get? budget-allocations { department-id: department-id, period: period })
    allocation (ok (get allocation-percentage allocation))
    err-department-not-found
  )
)

;; Calculate spending efficiency (spent vs allocated)
(define-read-only (get-spending-efficiency (department-id uint) (period uint))
  (match (map-get? budget-allocations { department-id: department-id, period: period })
    allocation
      (if (> (get allocated-amount allocation) u0)
        (ok (/ (* (get spent-amount allocation) u10000) (get allocated-amount allocation)))
        (ok u0)
      )
    err-department-not-found
  )
)

;; title: tax-transparency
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

