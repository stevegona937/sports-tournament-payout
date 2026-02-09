;; Sports Tournament Payout System
;; A blockchain-managed system for automatic prize distribution to tournament winners

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-amount (err u104))
(define-constant err-insufficient-funds (err u105))
(define-constant err-tournament-closed (err u106))
(define-constant err-tournament-active (err u107))
(define-constant err-already-registered (err u108))
(define-constant err-not-registered (err u109))
(define-constant err-already-paid (err u110))
(define-constant err-invalid-placement (err u111))
(define-constant err-tournament-not-finalized (err u112))

;; Data Variables
(define-data-var tournament-nonce uint u0)
(define-data-var match-nonce uint u0)
(define-data-var total-tournaments-created uint u0)
(define-data-var total-payouts-distributed uint u0)

;; Data Maps
(define-map tournaments
  { tournament-id: uint }
  {
    organizer: principal,
    name: (string-ascii 100),
    first-place-prize: uint,
    second-place-prize: uint,
    third-place-prize: uint,
    entry-fee: uint,
    total-prize-pool: uint,
    registered-teams: uint,
    max-teams: uint,
    is-active: bool,
    is-finalized: bool,
    created-at-block: uint
  }
)

(define-map team-registrations
  { tournament-id: uint, team: principal }
  {
    registered-at-block: uint,
    entry-fee-paid: uint,
    is-active: bool
  }
)

(define-map match-results
  { tournament-id: uint, match-id: uint }
  {
    team-a: principal,
    team-b: principal,
    winner: principal,
    score-a: uint,
    score-b: uint,
    verified: bool,
    recorded-at-block: uint,
    verified-by: principal
  }
)

(define-map team-payouts
  { tournament-id: uint, team: principal }
  {
    amount: uint,
    placement: uint,
    paid: bool,
    paid-at-block: uint
  }
)

(define-map tournament-placements
  { tournament-id: uint, placement: uint }
  {
    team: principal,
    prize-amount: uint,
    confirmed: bool
  }
)

(define-map team-statistics
  { tournament-id: uint, team: principal }
  {
    matches-played: uint,
    matches-won: uint,
    total-score: uint,
    points: uint
  }
)

;; Private Functions
(define-private (is-tournament-organizer (tournament-id uint) (sender principal))
  (match (map-get? tournaments { tournament-id: tournament-id })
    tournament (is-eq (get organizer tournament) sender)
    false
  )
)

(define-private (calculate-prize-pool (first uint) (second uint) (third uint))
  (+ (+ first second) third)
)

(define-private (increment-tournament-nonce)
  (let ((current (var-get tournament-nonce)))
    (var-set tournament-nonce (+ current u1))
    current
  )
)

(define-private (increment-match-nonce)
  (let ((current (var-get match-nonce)))
    (var-set match-nonce (+ current u1))
    current
  )
)

;; Public Functions

;; Create a new tournament
(define-public (create-tournament 
    (name (string-ascii 100))
    (first-place-prize uint)
    (second-place-prize uint)
    (third-place-prize uint)
    (entry-fee uint)
    (max-teams uint)
  )
  (let
    (
      (tournament-id (increment-tournament-nonce))
      (prize-pool (calculate-prize-pool first-place-prize second-place-prize third-place-prize))
    )
    (asserts! (> first-place-prize u0) err-invalid-amount)
    (asserts! (> max-teams u1) err-invalid-amount)
    (map-set tournaments
      { tournament-id: tournament-id }
      {
        organizer: tx-sender,
        name: name,
        first-place-prize: first-place-prize,
        second-place-prize: second-place-prize,
        third-place-prize: third-place-prize,
        entry-fee: entry-fee,
        total-prize-pool: prize-pool,
        registered-teams: u0,
        max-teams: max-teams,
        is-active: true,
        is-finalized: false,
        created-at-block: stacks-block-height
      }
    )
    (var-set total-tournaments-created (+ (var-get total-tournaments-created) u1))
    (ok tournament-id)
  )
)

;; Register a team for a tournament
(define-public (register-team (tournament-id uint))
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
      (entry-fee (get entry-fee tournament))
      (current-teams (get registered-teams tournament))
    )
    (asserts! (get is-active tournament) err-tournament-closed)
    (asserts! (< current-teams (get max-teams tournament)) err-invalid-amount)
    (asserts! (is-none (map-get? team-registrations { tournament-id: tournament-id, team: tx-sender })) err-already-registered)
    
    ;; Record registration
    (map-set team-registrations
      { tournament-id: tournament-id, team: tx-sender }
      {
        registered-at-block: stacks-block-height,
        entry-fee-paid: entry-fee,
        is-active: true
      }
    )
    
    ;; Initialize team statistics
    (map-set team-statistics
      { tournament-id: tournament-id, team: tx-sender }
      {
        matches-played: u0,
        matches-won: u0,
        total-score: u0,
        points: u0
      }
    )
    
    ;; Update tournament
    (map-set tournaments
      { tournament-id: tournament-id }
      (merge tournament { registered-teams: (+ current-teams u1) })
    )
    
    (ok true)
  )
)

;; Record match result (organizer only)
(define-public (record-match-result
    (tournament-id uint)
    (team-a principal)
    (team-b principal)
    (score-a uint)
    (score-b uint)
  )
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
      (match-id (increment-match-nonce))
      (winner (if (> score-a score-b) team-a team-b))
      (stats-a (unwrap! (map-get? team-statistics { tournament-id: tournament-id, team: team-a }) err-not-registered))
      (stats-b (unwrap! (map-get? team-statistics { tournament-id: tournament-id, team: team-b }) err-not-registered))
    )
    (asserts! (is-tournament-organizer tournament-id tx-sender) err-unauthorized)
    (asserts! (get is-active tournament) err-tournament-closed)
    (asserts! (is-some (map-get? team-registrations { tournament-id: tournament-id, team: team-a })) err-not-registered)
    (asserts! (is-some (map-get? team-registrations { tournament-id: tournament-id, team: team-b })) err-not-registered)
    
    ;; Record match
    (map-set match-results
      { tournament-id: tournament-id, match-id: match-id }
      {
        team-a: team-a,
        team-b: team-b,
        winner: winner,
        score-a: score-a,
        score-b: score-b,
        verified: true,
        recorded-at-block: stacks-block-height,
        verified-by: tx-sender
      }
    )
    
    ;; Update team A statistics
    (map-set team-statistics
      { tournament-id: tournament-id, team: team-a }
      {
        matches-played: (+ (get matches-played stats-a) u1),
        matches-won: (if (is-eq winner team-a) (+ (get matches-won stats-a) u1) (get matches-won stats-a)),
        total-score: (+ (get total-score stats-a) score-a),
        points: (if (is-eq winner team-a) (+ (get points stats-a) u3) (get points stats-a))
      }
    )
    
    ;; Update team B statistics
    (map-set team-statistics
      { tournament-id: tournament-id, team: team-b }
      {
        matches-played: (+ (get matches-played stats-b) u1),
        matches-won: (if (is-eq winner team-b) (+ (get matches-won stats-b) u1) (get matches-won stats-b)),
        total-score: (+ (get total-score stats-b) score-b),
        points: (if (is-eq winner team-b) (+ (get points stats-b) u3) (get points stats-b))
      }
    )
    
    (ok match-id)
  )
)

;; Set tournament placement (organizer only)
(define-public (set-placement
    (tournament-id uint)
    (team principal)
    (placement uint)
  )
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
      (prize-amount (if (is-eq placement u1)
                      (get first-place-prize tournament)
                      (if (is-eq placement u2)
                        (get second-place-prize tournament)
                        (if (is-eq placement u3)
                          (get third-place-prize tournament)
                          u0))))
    )
    (asserts! (is-tournament-organizer tournament-id tx-sender) err-unauthorized)
    (asserts! (get is-active tournament) err-tournament-closed)
    (asserts! (and (>= placement u1) (<= placement u3)) err-invalid-placement)
    (asserts! (is-some (map-get? team-registrations { tournament-id: tournament-id, team: team })) err-not-registered)
    
    ;; Set placement
    (map-set tournament-placements
      { tournament-id: tournament-id, placement: placement }
      {
        team: team,
        prize-amount: prize-amount,
        confirmed: true
      }
    )
    
    ;; Record payout info
    (map-set team-payouts
      { tournament-id: tournament-id, team: team }
      {
        amount: prize-amount,
        placement: placement,
        paid: false,
        paid-at-block: u0
      }
    )
    
    (ok true)
  )
)

;; Distribute payout to a team (organizer only)
(define-public (distribute-payout
    (tournament-id uint)
    (team principal)
  )
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
      (payout-info (unwrap! (map-get? team-payouts { tournament-id: tournament-id, team: team }) err-not-found))
    )
    (asserts! (is-tournament-organizer tournament-id tx-sender) err-unauthorized)
    (asserts! (not (get paid payout-info)) err-already-paid)
    (asserts! (> (get amount payout-info) u0) err-invalid-amount)
    
    ;; Mark as paid
    (map-set team-payouts
      { tournament-id: tournament-id, team: team }
      (merge payout-info { paid: true, paid-at-block: stacks-block-height })
    )
    
    (var-set total-payouts-distributed (+ (var-get total-payouts-distributed) u1))
    (ok (get amount payout-info))
  )
)

;; Finalize tournament (organizer only)
(define-public (finalize-tournament (tournament-id uint))
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
    )
    (asserts! (is-tournament-organizer tournament-id tx-sender) err-unauthorized)
    (asserts! (get is-active tournament) err-tournament-closed)
    
    (map-set tournaments
      { tournament-id: tournament-id }
      (merge tournament { is-active: false, is-finalized: true })
    )
    
    (ok true)
  )
)

;; Close tournament registration (organizer only)
(define-public (close-registration (tournament-id uint))
  (let
    (
      (tournament (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found))
    )
    (asserts! (is-tournament-organizer tournament-id tx-sender) err-unauthorized)
    (asserts! (get is-active tournament) err-tournament-closed)
    
    (map-set tournaments
      { tournament-id: tournament-id }
      (merge tournament { is-active: false })
    )
    
    (ok true)
  )
)

;; Read-only Functions

(define-read-only (get-tournament-details (tournament-id uint))
  (ok (map-get? tournaments { tournament-id: tournament-id }))
)

(define-read-only (get-team-registration (tournament-id uint) (team principal))
  (ok (map-get? team-registrations { tournament-id: tournament-id, team: team }))
)

(define-read-only (get-match-result (tournament-id uint) (match-id uint))
  (ok (map-get? match-results { tournament-id: tournament-id, match-id: match-id }))
)

(define-read-only (get-team-payout (tournament-id uint) (team principal))
  (ok (map-get? team-payouts { tournament-id: tournament-id, team: team }))
)

(define-read-only (get-tournament-placement (tournament-id uint) (placement uint))
  (ok (map-get? tournament-placements { tournament-id: tournament-id, placement: placement }))
)

(define-read-only (get-team-statistics (tournament-id uint) (team principal))
  (ok (map-get? team-statistics { tournament-id: tournament-id, team: team }))
)

(define-read-only (get-total-tournaments)
  (ok (var-get total-tournaments-created))
)

(define-read-only (get-total-payouts)
  (ok (var-get total-payouts-distributed))
)

(define-read-only (get-current-tournament-nonce)
  (ok (var-get tournament-nonce))
)

(define-read-only (get-current-match-nonce)
  (ok (var-get match-nonce))
)

(define-read-only (is-team-registered (tournament-id uint) (team principal))
  (ok (is-some (map-get? team-registrations { tournament-id: tournament-id, team: team })))
)

(define-read-only (get-tournament-organizer (tournament-id uint))
  (ok (get organizer (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found)))
)

(define-read-only (get-prize-pool-total (tournament-id uint))
  (ok (get total-prize-pool (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found)))
)

(define-read-only (get-registered-teams-count (tournament-id uint))
  (ok (get registered-teams (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found)))
)

(define-read-only (is-tournament-active (tournament-id uint))
  (ok (get is-active (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found)))
)

(define-read-only (is-tournament-finalized (tournament-id uint))
  (ok (get is-finalized (unwrap! (map-get? tournaments { tournament-id: tournament-id }) err-not-found)))
)

;; title: tournament-payout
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

