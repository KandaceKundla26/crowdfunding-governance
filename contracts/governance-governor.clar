;; title: governance-governor
;; version: 1.0.0
;; summary: Governance logic and proposal lifecycle for governance
;; description: Manages proposal creation, voting, quorum enforcement, and
;;              automated execution for decentralized governance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-voted (err u103))
(define-constant err-voting-closed (err u104))
(define-constant err-voting-open (err u105))
(define-constant err-quorum-not-met (err u106))
(define-constant err-proposal-failed (err u107))
(define-constant err-already-executed (err u108))
(define-constant err-insufficient-stake (err u109))

(define-constant min-proposal-stake u1000000) ;; 1 STX to create proposal
(define-constant voting-period u720) ;; ~5 days in blocks
(define-constant quorum-threshold u20) ;; 20% participation required
(define-constant approval-threshold u51) ;; 51% yes votes required

;; Proposal States
(define-constant state-pending u0)
(define-constant state-active u1)
(define-constant state-succeeded u2)
(define-constant state-failed u3)
(define-constant state-executed u4)
(define-constant state-cancelled u5)

;; Data Variables
(define-data-var next-proposal-id uint u1)
(define-data-var total-proposals uint u0)
(define-data-var total-votes-cast uint u0)
(define-data-var total-voting-power uint u0)

;; Data Maps
(define-map proposals
  uint
  {
    proposer: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    state: uint,
    votes-for: uint,
    votes-against: uint,
    total-votes: uint,
    created-at: uint,
    voting-starts: uint,
    voting-ends: uint,
    executed: bool
  }
)

(define-map votes
  { proposal-id: uint, voter: principal }
  {
    vote: bool,
    voting-power: uint,
    timestamp: uint
  }
)

(define-map voter-power principal uint)
(define-map proposal-voters uint (list 100 principal))

;; Public Functions

;; Register voting power (simplified staking)
(define-public (register-voter (power uint))
  (begin
    (asserts! (>= power min-proposal-stake) err-insufficient-stake)
    
    (try! (stx-transfer? power tx-sender (as-contract tx-sender)))
    
    (map-set voter-power tx-sender
      (+ (default-to u0 (map-get? voter-power tx-sender)) power)
    )
    
    (var-set total-voting-power (+ (var-get total-voting-power) power))
    
    (ok power)
  )
)

;; Withdraw voting power
(define-public (withdraw-voting-power (amount uint))
  (let
    (
      (current-power (default-to u0 (map-get? voter-power tx-sender)))
    )
    (asserts! (>= current-power amount) err-insufficient-stake)
    
    (try! (as-contract (stx-transfer? amount tx-sender tx-sender)))
    
    (map-set voter-power tx-sender (- current-power amount))
    (var-set total-voting-power (- (var-get total-voting-power) amount))
    
    (ok amount)
  )
)

;; Create a new proposal
(define-public (create-proposal (title (string-ascii 100)) (description (string-ascii 500)))
  (let
    (
      (proposal-id (var-get next-proposal-id))
      (voting-starts (+ stacks-block-height u10))
      (voting-ends (+ voting-starts voting-period))
      (proposer-power (default-to u0 (map-get? voter-power tx-sender)))
    )
    (asserts! (>= proposer-power min-proposal-stake) err-insufficient-stake)
    
    (map-set proposals proposal-id
      {
        proposer: tx-sender,
        title: title,
        description: description,
        state: state-pending,
        votes-for: u0,
        votes-against: u0,
        total-votes: u0,
        created-at: stacks-block-height,
        voting-starts: voting-starts,
        voting-ends: voting-ends,
        executed: false
      }
    )
    
    (map-set proposal-voters proposal-id (list))
    
    (var-set next-proposal-id (+ proposal-id u1))
    (var-set total-proposals (+ (var-get total-proposals) u1))
    
    (ok proposal-id)
  )
)

;; Activate proposal (automatically happens at voting-starts block)
(define-public (activate-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-eq (get state proposal) state-pending) err-unauthorized)
    (asserts! (>= stacks-block-height (get voting-starts proposal)) err-unauthorized)
    
    (map-set proposals proposal-id
      (merge proposal { state: state-active })
    )
    
    (ok true)
  )
)

;; Cast vote on proposal
(define-public (cast-vote (proposal-id uint) (vote-for bool))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (voter-stake (default-to u0 (map-get? voter-power tx-sender)))
    )
    (asserts! (> voter-stake u0) err-insufficient-stake)
    (asserts! (is-eq (get state proposal) state-active) err-voting-closed)
    (asserts! (>= stacks-block-height (get voting-starts proposal)) err-voting-closed)
    (asserts! (< stacks-block-height (get voting-ends proposal)) err-voting-closed)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    (map-set votes
      { proposal-id: proposal-id, voter: tx-sender }
      {
        vote: vote-for,
        voting-power: voter-stake,
        timestamp: stacks-block-height
      }
    )
    
    (map-set proposal-voters proposal-id
      (unwrap! (as-max-len? (append (default-to (list) (map-get? proposal-voters proposal-id)) tx-sender) u100) err-unauthorized)
    )
    
    (let
      (
        (new-for (if vote-for (+ (get votes-for proposal) voter-stake) (get votes-for proposal)))
        (new-against (if vote-for (get votes-against proposal) (+ (get votes-against proposal) voter-stake)))
        (new-total (+ (get total-votes proposal) voter-stake))
      )
      (map-set proposals proposal-id
        (merge proposal
          {
            votes-for: new-for,
            votes-against: new-against,
            total-votes: new-total
          }
        )
      )
    )
    
    (var-set total-votes-cast (+ (var-get total-votes-cast) u1))
    
    (ok true)
  )
)

;; Finalize proposal after voting period
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
      (total-power (var-get total-voting-power))
      (participation-pct (if (> total-power u0)
        (/ (* (get total-votes proposal) u100) total-power)
        u0
      ))
      (approval-pct (if (> (get total-votes proposal) u0)
        (/ (* (get votes-for proposal) u100) (get total-votes proposal))
        u0
      ))
    )
    (asserts! (is-eq (get state proposal) state-active) err-voting-closed)
    (asserts! (>= stacks-block-height (get voting-ends proposal)) err-voting-open)
    
    (let
      (
        (new-state
          (if (and
            (>= participation-pct quorum-threshold)
            (>= approval-pct approval-threshold)
          )
            state-succeeded
            state-failed
          )
        )
      )
      (map-set proposals proposal-id
        (merge proposal { state: new-state })
      )
      
      (ok new-state)
    )
  )
)

;; Execute successful proposal (simplified)
(define-public (execute-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (is-eq (get state proposal) state-succeeded) err-proposal-failed)
    (asserts! (not (get executed proposal)) err-already-executed)
    
    (map-set proposals proposal-id
      (merge proposal
        {
          state: state-executed,
          executed: true
        }
      )
    )
    
    (ok true)
  )
)

;; Cancel proposal (proposer or owner only, before activation)
(define-public (cancel-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals proposal-id) err-not-found))
    )
    (asserts! (or
      (is-eq tx-sender (get proposer proposal))
      (is-eq tx-sender contract-owner)
    ) err-unauthorized)
    (asserts! (is-eq (get state proposal) state-pending) err-voting-open)
    
    (map-set proposals proposal-id
      (merge proposal { state: state-cancelled })
    )
    
    (ok true)
  )
)

;; Read-Only Functions

(define-read-only (get-proposal (proposal-id uint))
  (ok (map-get? proposals proposal-id))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-voter-power (voter principal))
  (ok (default-to u0 (map-get? voter-power voter)))
)

(define-read-only (get-proposal-voters (proposal-id uint))
  (ok (default-to (list) (map-get? proposal-voters proposal-id)))
)

(define-read-only (get-governance-stats)
  (ok {
    total-proposals: (var-get total-proposals),
    total-votes-cast: (var-get total-votes-cast),
    total-voting-power: (var-get total-voting-power),
    next-proposal-id: (var-get next-proposal-id)
  })
)

(define-read-only (get-proposal-results (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
      (let
        (
          (total (get total-votes proposal))
        )
        (ok {
          votes-for: (get votes-for proposal),
          votes-against: (get votes-against proposal),
          total-votes: total,
          approval-percentage: (if (> total u0)
            (/ (* (get votes-for proposal) u100) total)
            u0
          ),
          participation-percentage: (if (> (var-get total-voting-power) u0)
            (/ (* total u100) (var-get total-voting-power))
            u0
          ),
          state: (get state proposal)
        })
      )
    err-not-found
  )
)

(define-read-only (can-vote (proposal-id uint) (voter principal))
  (match (map-get? proposals proposal-id)
    proposal
      (ok (and
        (is-eq (get state proposal) state-active)
        (>= stacks-block-height (get voting-starts proposal))
        (< stacks-block-height (get voting-ends proposal))
        (is-none (map-get? votes { proposal-id: proposal-id, voter: voter }))
        (> (default-to u0 (map-get? voter-power voter)) u0)
      ))
    err-not-found
  )
)

