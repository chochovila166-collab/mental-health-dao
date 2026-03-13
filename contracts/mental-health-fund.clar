;; Mental Health DAO - Crypto-Powered Art Therapy & Support Fund
;; A decentralized platform for community-driven mental health initiative funding

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-member (err u101))
(define-constant err-already-member (err u102))
(define-constant err-invalid-amount (err u103))
(define-constant err-proposal-not-found (err u104))
(define-constant err-already-voted (err u105))
(define-constant err-proposal-not-active (err u106))
(define-constant err-insufficient-votes (err u107))
(define-constant err-insufficient-funds (err u108))
(define-constant err-unauthorized (err u109))
(define-constant err-already-claimed (err u110))
(define-constant err-invalid-proposal (err u111))
(define-constant err-voting-closed (err u112))
(define-constant err-voting-still-open (err u113))
(define-constant err-invalid-status (err u114))

(define-constant minimum-contribution u1000000) ;; 1 STX minimum
(define-constant voting-period u1440) ;; blocks (~10 days)
(define-constant quorum-percentage u30) ;; 30% of voting power needed

;; Data Variables
(define-data-var total-treasury-balance uint u0)
(define-data-var total-members uint u0)
(define-data-var proposal-counter uint u0)
(define-data-var total-voting-power uint u0)
(define-data-var total-disbursed uint u0)
(define-data-var contract-paused bool false)

;; Data Maps
(define-map members
    principal
    {
        total-contributed: uint,
        voting-power: uint,
        join-block: uint,
        active: bool,
        proposals-submitted: uint
    }
)

(define-map proposals
    uint
    {
        proposer: principal,
        recipient: principal,
        amount: uint,
        title: (string-ascii 100),
        description: (string-ascii 500),
        votes-for: uint,
        votes-against: uint,
        status: (string-ascii 20),
        created-at: uint,
        voting-ends: uint,
        executed: bool,
        claimed: bool,
        beneficiary-count: uint
    }
)

(define-map votes
    { proposal-id: uint, voter: principal }
    { support: bool, voting-power: uint, timestamp: uint }
)

(define-map contribution-history
    { member: principal, contribution-id: uint }
    { amount: uint, timestamp: uint, block-height-val: uint }
)

(define-map member-contribution-count principal uint)

(define-map disbursement-records
    uint
    {
        proposal-id: uint,
        recipient: principal,
        amount: uint,
        timestamp: uint,
        block-height-val: uint
    }
)

(define-map disbursement-counter principal uint)

(define-map impact-reports
    uint
    {
        proposal-id: uint,
        beneficiaries-served: uint,
        report-text: (string-ascii 500),
        reported-at: uint,
        reporter: principal
    }
)

;; Private Functions
(define-private (is-member (account principal))
    (match (map-get? members account)
        member (get active member)
        false
    )
)

(define-private (get-member-voting-power (account principal))
    (match (map-get? members account)
        member (get voting-power member)
        u0
    )
)

(define-private (calculate-voting-power (contribution uint))
    (/ contribution u1000000) ;; 1 voting power per STX
)

(define-private (has-quorum (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal
            (let
                (
                    (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
                    (required-votes (/ (* (var-get total-voting-power) quorum-percentage) u100))
                )
                (>= total-votes required-votes)
            )
        false
    )
)

(define-private (proposal-approved (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (> (get votes-for proposal) (get votes-against proposal))
        false
    )
)

;; Read-Only Functions
(define-read-only (get-treasury-balance)
    (ok (var-get total-treasury-balance))
)

(define-read-only (get-member-info (account principal))
    (ok (map-get? members account))
)

(define-read-only (get-proposal (proposal-id uint))
    (ok (map-get? proposals proposal-id))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
    (ok (map-get? votes { proposal-id: proposal-id, voter: voter }))
)

(define-read-only (get-total-members)
    (ok (var-get total-members))
)

(define-read-only (get-total-voting-power)
    (ok (var-get total-voting-power))
)

(define-read-only (get-contribution-history (member principal) (contribution-id uint))
    (ok (map-get? contribution-history { member: member, contribution-id: contribution-id }))
)

(define-read-only (get-member-contribution-count (member principal))
    (ok (default-to u0 (map-get? member-contribution-count member)))
)

(define-read-only (get-disbursement-record (disbursement-id uint))
    (ok (map-get? disbursement-records disbursement-id))
)

(define-read-only (get-impact-report (proposal-id uint))
    (ok (map-get? impact-reports proposal-id))
)

(define-read-only (get-contract-stats)
    (ok {
        total-treasury: (var-get total-treasury-balance),
        total-members: (var-get total-members),
        total-proposals: (var-get proposal-counter),
        total-voting-power: (var-get total-voting-power),
        total-disbursed: (var-get total-disbursed),
        paused: (var-get contract-paused)
    })
)

(define-read-only (check-voting-ended (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (ok (>= stacks-block-height (get voting-ends proposal)))
        err-proposal-not-found
    )
)

(define-read-only (is-contract-paused)
    (ok (var-get contract-paused))
)

;; Public Functions
(define-public (contribute (amount uint))
    (let
        (
            (contributor tx-sender)
            (existing-member (map-get? members contributor))
            (new-voting-power (calculate-voting-power amount))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (>= amount minimum-contribution) err-invalid-amount)
        
        (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
        
        (match existing-member
            member
                (begin
                    (map-set members
                        contributor
                        {
                            total-contributed: (+ (get total-contributed member) amount),
                            voting-power: (+ (get voting-power member) new-voting-power),
                            join-block: (get join-block member),
                            active: true,
                            proposals-submitted: (get proposals-submitted member)
                        }
                    )
                    (var-set total-voting-power (+ (var-get total-voting-power) new-voting-power))
                )
                (begin
                    (map-set members
                        contributor
                        {
                            total-contributed: amount,
                            voting-power: new-voting-power,
                            join-block: stacks-block-height,
                            active: true,
                            proposals-submitted: u0
                        }
                    )
                    (var-set total-members (+ (var-get total-members) u1))
                    (var-set total-voting-power (+ (var-get total-voting-power) new-voting-power))
                )
        )
        
        (let
            (
                (contribution-count (default-to u0 (map-get? member-contribution-count contributor)))
            )
            (map-set contribution-history
                { member: contributor, contribution-id: contribution-count }
                { amount: amount, timestamp: stacks-block-height, block-height-val: stacks-block-height }
            )
            (map-set member-contribution-count contributor (+ contribution-count u1))
        )
        
        (var-set total-treasury-balance (+ (var-get total-treasury-balance) amount))
        (ok amount)
    )
)

(define-public (submit-proposal 
    (recipient principal)
    (amount uint)
    (title (string-ascii 100))
    (description (string-ascii 500))
    (beneficiary-count uint)
)
    (let
        (
            (proposer tx-sender)
            (proposal-id (+ (var-get proposal-counter) u1))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-member proposer) err-not-member)
        (asserts! (> amount u0) err-invalid-amount)
        (asserts! (<= amount (var-get total-treasury-balance)) err-insufficient-funds)
        (asserts! (> beneficiary-count u0) err-invalid-proposal)
        
        (map-set proposals
            proposal-id
            {
                proposer: proposer,
                recipient: recipient,
                amount: amount,
                title: title,
                description: description,
                votes-for: u0,
                votes-against: u0,
                status: "active",
                created-at: stacks-block-height,
                voting-ends: (+ stacks-block-height voting-period),
                executed: false,
                claimed: false,
                beneficiary-count: beneficiary-count
            }
        )
        
        (match (map-get? members proposer)
            member
                (map-set members
                    proposer
                    (merge member { proposals-submitted: (+ (get proposals-submitted member) u1) })
                )
            false
        )
        
        (var-set proposal-counter proposal-id)
        (ok proposal-id)
    )
)

(define-public (vote-on-proposal (proposal-id uint) (support bool))
    (let
        (
            (voter tx-sender)
            (voter-power (get-member-voting-power voter))
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-member voter) err-not-member)
        (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: voter })) err-already-voted)
        (asserts! (< stacks-block-height (get voting-ends proposal)) err-voting-closed)
        (asserts! (is-eq (get status proposal) "active") err-proposal-not-active)
        
        (map-set votes
            { proposal-id: proposal-id, voter: voter }
            { support: support, voting-power: voter-power, timestamp: stacks-block-height }
        )
        
        (map-set proposals
            proposal-id
            (merge proposal {
                votes-for: (if support (+ (get votes-for proposal) voter-power) (get votes-for proposal)),
                votes-against: (if support (get votes-against proposal) (+ (get votes-against proposal) voter-power))
            })
        )
        
        (ok true)
    )
)

(define-public (finalize-proposal (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (>= stacks-block-height (get voting-ends proposal)) err-voting-still-open)
        (asserts! (is-eq (get status proposal) "active") err-invalid-status)
        (asserts! (not (get executed proposal)) err-already-claimed)
        
        (if (and (has-quorum proposal-id) (proposal-approved proposal-id))
            (begin
                (map-set proposals
                    proposal-id
                    (merge proposal { status: "approved", executed: true })
                )
                (ok "approved")
            )
            (begin
                (map-set proposals
                    proposal-id
                    (merge proposal { status: "rejected", executed: true })
                )
                (ok "rejected")
            )
        )
    )
)

(define-public (claim-approved-funds (proposal-id uint))
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
            (recipient (get recipient proposal))
            (amount (get amount proposal))
        )
        (asserts! (not (var-get contract-paused)) err-unauthorized)
        (asserts! (is-eq (get status proposal) "approved") err-proposal-not-active)
        (asserts! (not (get claimed proposal)) err-already-claimed)
        (asserts! (or (is-eq tx-sender recipient) (is-eq tx-sender (get proposer proposal))) err-unauthorized)
        (asserts! (>= (var-get total-treasury-balance) amount) err-insufficient-funds)
        
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        
        (map-set proposals
            proposal-id
            (merge proposal { claimed: true })
        )
        
        (let
            (
                (disbursement-count (default-to u0 (map-get? disbursement-counter recipient)))
            )
            (map-set disbursement-records
                disbursement-count
                {
                    proposal-id: proposal-id,
                    recipient: recipient,
                    amount: amount,
                    timestamp: stacks-block-height,
                    block-height-val: stacks-block-height
                }
            )
            (map-set disbursement-counter recipient (+ disbursement-count u1))
        )
        
        (var-set total-treasury-balance (- (var-get total-treasury-balance) amount))
        (var-set total-disbursed (+ (var-get total-disbursed) amount))
        (ok amount)
    )
)

(define-public (submit-impact-report 
    (proposal-id uint)
    (beneficiaries-served uint)
    (report-text (string-ascii 500))
)
    (let
        (
            (proposal (unwrap! (map-get? proposals proposal-id) err-proposal-not-found))
            (reporter tx-sender)
        )
        (asserts! (or 
            (is-eq reporter (get recipient proposal))
            (is-eq reporter (get proposer proposal))
        ) err-unauthorized)
        (asserts! (get claimed proposal) err-invalid-status)
        (asserts! (> beneficiaries-served u0) err-invalid-amount)
        
        (map-set impact-reports
            proposal-id
            {
                proposal-id: proposal-id,
                beneficiaries-served: beneficiaries-served,
                report-text: report-text,
                reported-at: stacks-block-height,
                reporter: reporter
            }
        )
        
        (ok true)
    )
)

(define-public (toggle-pause)
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (var-set contract-paused (not (var-get contract-paused)))
        (ok (var-get contract-paused))
    )
)

(define-public (emergency-withdraw (amount uint) (recipient principal))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        (asserts! (<= amount (var-get total-treasury-balance)) err-insufficient-funds)
        (try! (as-contract (stx-transfer? amount tx-sender recipient)))
        (var-set total-treasury-balance (- (var-get total-treasury-balance) amount))
        (ok amount)
    )
)

;; title: mental-health-fund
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

