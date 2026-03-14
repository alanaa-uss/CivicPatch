;; title: CivicPatch
;; version: 1.0.0
;; summary: Community-improvement project selection and local initiative prioritization
;; description: CivicPatch enables communities to propose, vote on, and prioritize
;;   local improvement initiatives on-chain. Residents can submit project proposals,
;;   stake tokens to signal priority, and the community collectively decides which
;;   projects move forward.

;; =====================
;; Constants
;; =====================

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Error codes
(define-constant ERR_NOT_AUTHORIZED (err u100))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_VOTED (err u102))
(define-constant ERR_PROPOSAL_EXPIRED (err u103))
(define-constant ERR_PROPOSAL_STILL_ACTIVE (err u104))
(define-constant ERR_INVALID_TITLE (err u105))
(define-constant ERR_INVALID_DESCRIPTION (err u106))
(define-constant ERR_INVALID_DURATION (err u107))
(define-constant ERR_PROPOSAL_FINALIZED (err u108))
(define-constant ERR_INSUFFICIENT_STAKE (err u109))
(define-constant ERR_NO_STAKE_TO_RECLAIM (err u110))
(define-constant ERR_INVALID_CATEGORY (err u111))

;; Proposal status values
(define-constant STATUS_ACTIVE u1)
(define-constant STATUS_APPROVED u2)
(define-constant STATUS_REJECTED u3)

;; Voting parameters
(define-constant MIN_VOTE_DURATION u144)    ;; ~1 day in blocks
(define-constant MAX_VOTE_DURATION u4320)   ;; ~30 days in blocks
(define-constant MIN_STAKE_AMOUNT u1000000) ;; 1 STX in microSTX
(define-constant APPROVAL_THRESHOLD u60)    ;; 60% approval needed

;; =====================
;; Data Variables
;; =====================

;; Auto-incrementing proposal ID counter
(define-data-var proposal-counter uint u0)

;; Total number of finalized proposals
(define-data-var total-finalized uint u0)

;; =====================
;; Data Maps
;; =====================

;; Core proposal storage
(define-map proposals uint {
    title: (string-ascii 80),
    description: (string-ascii 280),
    category: (string-ascii 40),
    proposer: principal,
    start-block: uint,
    end-block: uint,
    votes-for: uint,
    votes-against: uint,
    total-staked: uint,
    status: uint
})

;; Track whether a user has voted on a specific proposal
(define-map voter-record { proposal-id: uint, voter: principal } { vote: bool, staked: uint })

;; Track each user's total active stakes across all proposals
(define-map user-stakes principal uint)

;; =====================
;; Private Functions
;; =====================

;; Check if a proposal is currently within its voting window
(define-private (is-proposal-active (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (and
            (is-eq (get status proposal) STATUS_ACTIVE)
            (<= stacks-block-height (get end-block proposal))
            (>= stacks-block-height (get start-block proposal))
        )
        false
    )
)

;; Check if the voting period has ended
(define-private (is-voting-ended (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (> stacks-block-height (get end-block proposal))
        false
    )
)

;; =====================
;; Public Functions
;; =====================

;; Submit a new community improvement proposal
(define-public (submit-proposal
    (title (string-ascii 80))
    (description (string-ascii 280))
    (category (string-ascii 40))
    (duration uint))
    (let (
        (new-id (+ (var-get proposal-counter) u1))
    )
        ;; Validate inputs
        (asserts! (> (len title) u0) ERR_INVALID_TITLE)
        (asserts! (> (len description) u0) ERR_INVALID_DESCRIPTION)
        (asserts! (> (len category) u0) ERR_INVALID_CATEGORY)
        (asserts! (and (>= duration MIN_VOTE_DURATION) (<= duration MAX_VOTE_DURATION)) ERR_INVALID_DURATION)

        ;; Store the proposal
        (map-set proposals new-id {
            title: title,
            description: description,
            category: category,
            proposer: tx-sender,
            start-block: stacks-block-height,
            end-block: (+ stacks-block-height duration),
            votes-for: u0,
            votes-against: u0,
            total-staked: u0,
            status: STATUS_ACTIVE
        })

        ;; Increment counter
        (var-set proposal-counter new-id)

        (ok new-id)
    )
)

;; Cast a vote on an active proposal with an STX stake
(define-public (vote (proposal-id uint) (support bool) (stake-amount uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (existing-vote (map-get? voter-record { proposal-id: proposal-id, voter: tx-sender }))
        (current-user-stakes (default-to u0 (map-get? user-stakes tx-sender)))
    )
        ;; Ensure the proposal is still active
        (asserts! (is-proposal-active proposal-id) ERR_PROPOSAL_EXPIRED)
        ;; Ensure the proposal has not been finalized early
        (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_PROPOSAL_FINALIZED)
        ;; Prevent double voting
        (asserts! (is-none existing-vote) ERR_ALREADY_VOTED)
        ;; Validate stake amount
        (asserts! (>= stake-amount MIN_STAKE_AMOUNT) ERR_INSUFFICIENT_STAKE)

        ;; Transfer stake from voter to contract
        (try! (stx-transfer? stake-amount tx-sender (as-contract tx-sender)))

        ;; Record the vote
        (map-set voter-record
            { proposal-id: proposal-id, voter: tx-sender }
            { vote: support, staked: stake-amount }
        )

        ;; Update user total stakes
        (map-set user-stakes tx-sender (+ current-user-stakes stake-amount))

        ;; Update proposal vote tallies and total staked
        (map-set proposals proposal-id
            (merge proposal {
                votes-for: (if support (+ (get votes-for proposal) u1) (get votes-for proposal)),
                votes-against: (if support (get votes-against proposal) (+ (get votes-against proposal) u1)),
                total-staked: (+ (get total-staked proposal) stake-amount)
            })
        )

        (ok true)
    )
)

;; Finalize a proposal after voting period ends
(define-public (finalize-proposal (proposal-id uint))
    (let (
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (total-votes (+ (get votes-for proposal) (get votes-against proposal)))
        (approval-pct (if (> total-votes u0)
            (/ (* (get votes-for proposal) u100) total-votes)
            u0
        ))
        (new-status (if (>= approval-pct APPROVAL_THRESHOLD) STATUS_APPROVED STATUS_REJECTED))
    )
        ;; Must still be active (not already finalized)
        (asserts! (is-eq (get status proposal) STATUS_ACTIVE) ERR_PROPOSAL_FINALIZED)
        ;; Voting period must have ended
        (asserts! (is-voting-ended proposal-id) ERR_PROPOSAL_STILL_ACTIVE)

        ;; Update proposal status
        (map-set proposals proposal-id
            (merge proposal { status: new-status })
        )

        ;; Increment finalized counter
        (var-set total-finalized (+ (var-get total-finalized) u1))

        (ok new-status)
    )
)

;; Reclaim staked STX after a proposal has been finalized
(define-public (reclaim-stake (proposal-id uint))
    (let (
        (caller tx-sender)
        (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
        (vote-data (unwrap! (map-get? voter-record { proposal-id: proposal-id, voter: tx-sender }) ERR_NO_STAKE_TO_RECLAIM))
        (staked (get staked vote-data))
        (current-user-stakes (default-to u0 (map-get? user-stakes tx-sender)))
    )
        ;; Proposal must be finalized
        (asserts! (or (is-eq (get status proposal) STATUS_APPROVED) (is-eq (get status proposal) STATUS_REJECTED)) ERR_PROPOSAL_STILL_ACTIVE)
        ;; Must have a stake to reclaim
        (asserts! (> staked u0) ERR_NO_STAKE_TO_RECLAIM)

        ;; Return the staked STX to the caller
        (try! (as-contract (stx-transfer? staked tx-sender caller)))

        ;; Update: zero out the stake in the voter record so it cannot be reclaimed again
        (map-set voter-record
            { proposal-id: proposal-id, voter: tx-sender }
            { vote: (get vote vote-data), staked: u0 }
        )

        ;; Update user total stakes
        (map-set user-stakes tx-sender
            (if (>= current-user-stakes staked)
                (- current-user-stakes staked)
                u0
            )
        )

        (ok staked)
    )
)

;; =====================
;; Read-Only Functions
;; =====================

;; Get full proposal details
(define-read-only (get-proposal (proposal-id uint))
    (map-get? proposals proposal-id)
)

;; Get the total number of proposals created
(define-read-only (get-proposal-count)
    (var-get proposal-counter)
)

;; Get the total number of finalized proposals
(define-read-only (get-finalized-count)
    (var-get total-finalized)
)

;; Check if a specific user has voted on a proposal
(define-read-only (get-vote-record (proposal-id uint) (voter principal))
    (map-get? voter-record { proposal-id: proposal-id, voter: voter })
)

;; Get total active stakes for a user
(define-read-only (get-user-total-stakes (user principal))
    (default-to u0 (map-get? user-stakes user))
)

;; Check if a proposal is currently accepting votes
(define-read-only (is-active (proposal-id uint))
    (ok (is-proposal-active proposal-id))
)

;; Get the voting results summary for a proposal
(define-read-only (get-vote-summary (proposal-id uint))
    (match (map-get? proposals proposal-id)
        proposal (ok {
            votes-for: (get votes-for proposal),
            votes-against: (get votes-against proposal),
            total-staked: (get total-staked proposal),
            status: (get status proposal),
            blocks-remaining: (if (> (get end-block proposal) stacks-block-height)
                (- (get end-block proposal) stacks-block-height)
                u0
            )
        })
        ERR_PROPOSAL_NOT_FOUND
    )
)
