;; Electron Achievement Network Smart Contract
;; A cross-game achievement and reputation system

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-difficulty (err u104))

;; Data Variables
(define-data-var next-achievement-id uint u0)
(define-data-var next-nft-id uint u0)
(define-data-var platform-fee uint u250) ;; 2.5% in basis points

;; Data Maps
(define-map registered-games
  principal
  {
    name: (string-ascii 50),
    active: bool,
    integration-fee: uint
  }
)

(define-map player-profiles
  principal
  {
    reputation-score: uint,
    total-achievements: uint,
    governance-tokens: uint,
    joined-at: uint
  }
)

(define-map achievements
  uint
  {
    game-developer: principal,
    achievement-name: (string-ascii 100),
    difficulty-rating: uint,
    reward-amount: uint,
    created-at: uint,
    total-earned: uint
  }
)

(define-map player-achievements
  {player: principal, achievement-id: uint}
  {
    earned-at: uint,
    skill-level: uint,
    verified: bool
  }
)

(define-map achievement-nfts
  uint
  {
    owner: principal,
    achievement-id: uint,
    evolution-level: uint,
    minted-at: uint,
    last-updated: uint
  }
)

(define-map nft-ownership
  {owner: principal, nft-id: uint}
  bool
)

;; Public Functions

;; Register a game developer
(define-public (register-game (game-name (string-ascii 50)) (integration-fee uint))
  (begin
    (asserts! (is-none (map-get? registered-games tx-sender)) err-already-exists)
    (ok (map-set registered-games tx-sender {
      name: game-name,
      active: true,
      integration-fee: integration-fee
    }))
  )
)

;; Create a new achievement (game developers only)
(define-public (create-achievement 
  (achievement-name (string-ascii 100))
  (difficulty-rating uint)
  (reward-amount uint))
  (let
    (
      (achievement-id (var-get next-achievement-id))
      (game-info (map-get? registered-games tx-sender))
    )
    (asserts! (is-some game-info) err-unauthorized)
    (asserts! (and (>= difficulty-rating u1) (<= difficulty-rating u100)) err-invalid-difficulty)
    (map-set achievements achievement-id {
      game-developer: tx-sender,
      achievement-name: achievement-name,
      difficulty-rating: difficulty-rating,
      reward-amount: reward-amount,
      created-at: block-height,
      total-earned: u0
    })
    (var-set next-achievement-id (+ achievement-id u1))
    (ok achievement-id)
  )
)

;; Award achievement to player
(define-public (award-achievement 
  (player principal)
  (achievement-id uint)
  (skill-level uint))
  (let
    (
      (achievement-data (unwrap! (map-get? achievements achievement-id) err-not-found))
      (game-info (map-get? registered-games tx-sender))
    )
    (asserts! (is-some game-info) err-unauthorized)
    (asserts! (is-eq (get game-developer achievement-data) tx-sender) err-unauthorized)
    
    ;; Update or create player profile
    (match (map-get? player-profiles player)
      profile (map-set player-profiles player {
        reputation-score: (+ (get reputation-score profile) (get difficulty-rating achievement-data)),
        total-achievements: (+ (get total-achievements profile) u1),
        governance-tokens: (+ (get governance-tokens profile) (get reward-amount achievement-data)),
        joined-at: (get joined-at profile)
      })
      (map-set player-profiles player {
        reputation-score: (get difficulty-rating achievement-data),
        total-achievements: u1,
        governance-tokens: (get reward-amount achievement-data),
        joined-at: block-height
      })
    )
    
    ;; Record achievement
    (map-set player-achievements {player: player, achievement-id: achievement-id} {
      earned-at: block-height,
      skill-level: skill-level,
      verified: true
    })
    
    ;; Update achievement stats
    (map-set achievements achievement-id 
      (merge achievement-data {total-earned: (+ (get total-earned achievement-data) u1)})
    )
    
    (ok true)
  )
)

;; Mint achievement NFT
(define-public (mint-achievement-nft (achievement-id uint))
  (let
    (
      (nft-id (var-get next-nft-id))
      (player-achievement (map-get? player-achievements {player: tx-sender, achievement-id: achievement-id}))
    )
    (asserts! (is-some player-achievement) err-not-found)
    (asserts! (get verified (unwrap-panic player-achievement)) err-unauthorized)
    
    (map-set achievement-nfts nft-id {
      owner: tx-sender,
      achievement-id: achievement-id,
      evolution-level: u1,
      minted-at: block-height,
      last-updated: block-height
    })
    
    (map-set nft-ownership {owner: tx-sender, nft-id: nft-id} true)
    (var-set next-nft-id (+ nft-id u1))
    (ok nft-id)
  )
)

;; Evolve NFT based on continued performance
(define-public (evolve-nft (nft-id uint) (new-skill-level uint))
  (let
    (
      (nft-data (unwrap! (map-get? achievement-nfts nft-id) err-not-found))
    )
    (asserts! (is-eq (get owner nft-data) tx-sender) err-unauthorized)
    
    (map-set achievement-nfts nft-id 
      (merge nft-data {
        evolution-level: (+ (get evolution-level nft-data) u1),
        last-updated: block-height
      })
    )
    (ok true)
  )
)

;; Transfer NFT
(define-public (transfer-nft (nft-id uint) (recipient principal))
  (let
    (
      (nft-data (unwrap! (map-get? achievement-nfts nft-id) err-not-found))
    )
    (asserts! (is-eq (get owner nft-data) tx-sender) err-unauthorized)
    
    (map-delete nft-ownership {owner: tx-sender, nft-id: nft-id})
    (map-set nft-ownership {owner: recipient, nft-id: nft-id} true)
    (map-set achievement-nfts nft-id (merge nft-data {owner: recipient}))
    (ok true)
  )
)

;; Update platform fee (owner only)
(define-public (update-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set platform-fee new-fee)
    (ok true)
  )
)

;; Read-only functions

(define-read-only (get-player-profile (player principal))
  (map-get? player-profiles player)
)

(define-read-only (get-achievement (achievement-id uint))
  (map-get? achievements achievement-id)
)

(define-read-only (get-player-achievement (player principal) (achievement-id uint))
  (map-get? player-achievements {player: player, achievement-id: achievement-id})
)

(define-read-only (get-nft-data (nft-id uint))
  (map-get? achievement-nfts nft-id)
)

(define-read-only (get-game-info (game-developer principal))
  (map-get? registered-games game-developer)
)

(define-read-only (get-platform-fee)
  (var-get platform-fee)
)

(define-read-only (owns-nft (owner principal) (nft-id uint))
  (default-to false (map-get? nft-ownership {owner: owner, nft-id: nft-id}))
)