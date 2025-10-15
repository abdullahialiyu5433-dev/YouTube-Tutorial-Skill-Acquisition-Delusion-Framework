;; Tutorial Complexity Underestimation Predictor
;; Calculates how '5-minute beginner tutorial' becomes 5-hour frustration session with 12 additional prerequisite tutorials

;; Define constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_NOT_AUTHORIZED (err u401))
(define-constant ERR_INVALID_INPUT (err u400))
(define-constant ERR_TUTORIAL_NOT_FOUND (err u404))
(define-constant ERR_PREDICTION_FAILED (err u500))
(define-constant MAX_PREREQUISITES u20)
(define-constant COMPLEXITY_MULTIPLIER u150) ;; 1.5x base multiplier

;; Define data structures
(define-map tutorial-metadata
    { tutorial-id: (string-ascii 256) }
    {
        title: (string-ascii 256),
        claimed-duration: uint,  ;; Minutes as claimed
        difficulty-level: (string-ascii 20), ;; beginner, intermediate, advanced
        prerequisites-count: uint,
        skill-categories: (list 10 (string-ascii 50)),
        creator-reputation: uint, ;; 1-100 scale
        creation-date: uint,
        total-predictions: uint,
        accuracy-score: uint
    }
)

(define-map complexity-predictions
    { user: principal, tutorial-id: (string-ascii 256) }
    {
        predicted-duration: uint,
        predicted-prerequisites: uint,
        frustration-level: uint,
        confidence-score: uint,
        prediction-timestamp: uint,
        actual-duration: uint,
        actual-prerequisites: uint,
        prediction-accuracy: uint
    }
)

(define-map user-learning-patterns
    { user: principal }
    {
        experience-level: uint, ;; 1-100
        completed-tutorials: uint,
        average-time-multiplier: uint, ;; How much longer they take vs claimed
        attention-span: uint, ;; Minutes before giving up
        prerequisite-discovery-rate: uint, ;; How often they find missing prereqs
        frustration-tolerance: uint, ;; 1-10 scale
        learning-speed: uint ;; 1-10 scale
    }
)

(define-map prerequisite-chains
    { base-tutorial: (string-ascii 256), prerequisite: (string-ascii 256) }
    {
        dependency-strength: uint, ;; How critical this prerequisite is
        discovery-probability: uint, ;; Likelihood user will need this
        additional-time: uint ;; Minutes this prerequisite adds
    }
)

(define-map frustration-metrics
    { tutorial-id: (string-ascii 256) }
    {
        abandonment-rate: uint,
        average-attempts: uint,
        common-failure-points: (list 5 uint), ;; Timestamps where people quit
        prerequisite-confusion: uint,
        time-underestimation: uint
    }
)

;; Define variables
(define-data-var tutorial-counter uint u0)
(define-data-var total-predictions uint u0)
(define-data-var global-underestimation-factor uint u200) ;; Global 2x underestimation

;; Helper functions

;; Calculate base complexity score
(define-private (calculate-base-complexity 
    (claimed-duration uint) 
    (difficulty (string-ascii 20))
    (prerequisites uint)
)
    (let (
        (difficulty-multiplier (if (is-eq difficulty "beginner") 
            u100
            (if (is-eq difficulty "intermediate") 
                u150
                (if (is-eq difficulty "advanced") 
                    u250
                    u200 ;; default
                )
            )
        ))
        (prereq-factor (+ u100 (* prerequisites u25)))
        (base-score (/ (* claimed-duration difficulty-multiplier prereq-factor) u10000))
    )
        (if (> base-score u1) base-score u1)
    )
)

;; Calculate user-specific time multiplier
(define-private (calculate-time-multiplier (user principal) (complexity uint))
    (let (
        (pattern (default-to 
            {
                experience-level: u20,
                completed-tutorials: u0,
                average-time-multiplier: u200,
                attention-span: u30,
                prerequisite-discovery-rate: u70,
                frustration-tolerance: u5,
                learning-speed: u5
            }
            (map-get? user-learning-patterns { user: user })
        ))
        (experience-factor (/ u1000 (+ (get experience-level pattern) u10)))
        (speed-factor (/ u1000 (* (get learning-speed pattern) u100)))
        (multiplier (+ experience-factor speed-factor complexity))
    )
        (if (< multiplier u1000) multiplier u1000) ;; Cap at 10x multiplier
    )
)

;; Calculate frustration probability
(define-private (calculate-frustration-level 
    (complexity uint) 
    (user-tolerance uint)
    (prerequisite-gap uint)
)
    (let (
        (base-frustration (* complexity u2))
        (tolerance-adjustment (/ base-frustration user-tolerance))
        (prereq-frustration (* prerequisite-gap u30))
        (total-frustration (+ tolerance-adjustment prereq-frustration))
    )
        (if (< total-frustration u100) total-frustration u100)
    )
)

;; Public functions

;; Register a new tutorial with metadata
(define-public (register-tutorial
    (tutorial-id (string-ascii 256))
    (title (string-ascii 256))
    (claimed-duration uint)
    (difficulty-level (string-ascii 20))
    (skill-categories (list 10 (string-ascii 50)))
    (creator-reputation uint)
)
    (begin
        (asserts! (> claimed-duration u0) ERR_INVALID_INPUT)
        (asserts! (<= creator-reputation u100) ERR_INVALID_INPUT)
        
        (map-set tutorial-metadata
            { tutorial-id: tutorial-id }
            {
                title: title,
                claimed-duration: claimed-duration,
                difficulty-level: difficulty-level,
                prerequisites-count: u0,
                skill-categories: skill-categories,
                creator-reputation: creator-reputation,
                creation-date: stacks-block-height,
                total-predictions: u0,
                accuracy-score: u0
            }
        )
        
        (var-set tutorial-counter (+ (var-get tutorial-counter) u1))
        (ok tutorial-id)
    )
)

;; Generate complexity prediction for a user
(define-public (generate-prediction 
    (tutorial-id (string-ascii 256))
)
    (let (
        (user tx-sender)
        (tutorial (unwrap! (map-get? tutorial-metadata { tutorial-id: tutorial-id }) ERR_TUTORIAL_NOT_FOUND))
        (base-complexity (calculate-base-complexity
            (get claimed-duration tutorial)
            (get difficulty-level tutorial)
            (get prerequisites-count tutorial)
        ))
        (user-multiplier (calculate-time-multiplier user base-complexity))
        (predicted-duration (/ (* (get claimed-duration tutorial) user-multiplier) u100))
        (predicted-prereqs (+ (get prerequisites-count tutorial) 
            (/ (* base-complexity u3) u100)))
        (user-pattern (default-to 
            { frustration-tolerance: u5 }
            (map-get? user-learning-patterns { user: user })
        ))
        (frustration (calculate-frustration-level 
            base-complexity 
            (get frustration-tolerance user-pattern)
            predicted-prereqs
        ))
        (confidence (if (> (- u100 frustration) u10) (- u100 frustration) u10))
    )
        ;; Store prediction
        (map-set complexity-predictions
            { user: user, tutorial-id: tutorial-id }
            {
                predicted-duration: predicted-duration,
                predicted-prerequisites: predicted-prereqs,
                frustration-level: frustration,
                confidence-score: confidence,
                prediction-timestamp: stacks-block-height,
                actual-duration: u0,
                actual-prerequisites: u0,
                prediction-accuracy: u0
            }
        )
        
        ;; Update tutorial stats
        (map-set tutorial-metadata
            { tutorial-id: tutorial-id }
            (merge tutorial {
                total-predictions: (+ (get total-predictions tutorial) u1)
            })
        )
        
        (var-set total-predictions (+ (var-get total-predictions) u1))
        
        (ok {
            predicted-time-minutes: predicted-duration,
            predicted-prerequisites: predicted-prereqs,
            frustration-probability: frustration,
            confidence-level: confidence,
            reality-check: (if (> predicted-duration (* (get claimed-duration tutorial) u3))
                "Warning: This will likely take much longer than advertised"
                "Reasonable time estimate - proceed with caution"
            )
        })
    )
)

;; Update user learning pattern based on completed tutorial
(define-public (update-learning-pattern
    (tutorial-id (string-ascii 256))
    (actual-duration uint)
    (actual-prerequisites uint)
    (gave-up bool)
)
    (let (
        (user tx-sender)
        (prediction-key { user: user, tutorial-id: tutorial-id })
        (prediction (unwrap! (map-get? complexity-predictions prediction-key) ERR_TUTORIAL_NOT_FOUND))
        (tutorial (unwrap! (map-get? tutorial-metadata { tutorial-id: tutorial-id }) ERR_TUTORIAL_NOT_FOUND))
        (time-accuracy (if (> (get predicted-duration prediction) u0)
            (if (< (/ (* actual-duration u100) (get predicted-duration prediction)) u100) 
                (/ (* actual-duration u100) (get predicted-duration prediction)) u100)
            u50))
        (prereq-accuracy (if (> (get predicted-prerequisites prediction) u0)
            (if (< (/ (* actual-prerequisites u100) (get predicted-prerequisites prediction)) u100)
                (/ (* actual-prerequisites u100) (get predicted-prerequisites prediction)) u100)
            u50))
        (overall-accuracy (/ (+ time-accuracy prereq-accuracy) u2))
    )
        ;; Update prediction with actual results
        (map-set complexity-predictions
            prediction-key
            (merge prediction {
                actual-duration: actual-duration,
                actual-prerequisites: actual-prerequisites,
                prediction-accuracy: overall-accuracy
            })
        )
        
        ;; Update user learning pattern
        (unwrap-panic (update-user-pattern user actual-duration tutorial gave-up))
        
        ;; Update tutorial accuracy score
        (unwrap-panic (update-tutorial-accuracy tutorial-id overall-accuracy))
        
        (ok overall-accuracy)
    )
)

;; Add prerequisite dependency
(define-public (add-prerequisite-dependency
    (base-tutorial (string-ascii 256))
    (prerequisite (string-ascii 256))
    (dependency-strength uint)
    (additional-time uint)
)
    (begin
        (asserts! (<= dependency-strength u100) ERR_INVALID_INPUT)
        (asserts! (is-some (map-get? tutorial-metadata { tutorial-id: base-tutorial })) ERR_TUTORIAL_NOT_FOUND)
        
        (map-set prerequisite-chains
            { base-tutorial: base-tutorial, prerequisite: prerequisite }
            {
                dependency-strength: dependency-strength,
                discovery-probability: (if (< (+ dependency-strength u20) u95) (+ dependency-strength u20) u95),
                additional-time: additional-time
            }
        )
        
        ;; Update prerequisite count in tutorial metadata
        (let (
            (tutorial (unwrap! (map-get? tutorial-metadata { tutorial-id: base-tutorial }) ERR_TUTORIAL_NOT_FOUND))
        )
            (map-set tutorial-metadata
                { tutorial-id: base-tutorial }
                (merge tutorial {
                    prerequisites-count: (+ (get prerequisites-count tutorial) u1)
                })
            )
        )
        
        (ok true)
    )
)

;; Private helper functions

;; Update user learning pattern based on experience
(define-private (update-user-pattern (user principal) (actual-time uint) (tutorial {title: (string-ascii 256), claimed-duration: uint, difficulty-level: (string-ascii 20), prerequisites-count: uint, skill-categories: (list 10 (string-ascii 50)), creator-reputation: uint, creation-date: uint, total-predictions: uint, accuracy-score: uint}) (gave-up bool))
    (let (
        (pattern (default-to 
            {
                experience-level: u20,
                completed-tutorials: u0,
                average-time-multiplier: u200,
                attention-span: u30,
                prerequisite-discovery-rate: u70,
                frustration-tolerance: u5,
                learning-speed: u5
            }
            (map-get? user-learning-patterns { user: user })
        ))
        (time-multiplier (if (> (get claimed-duration tutorial) u0)
            (/ (* actual-time u100) (get claimed-duration tutorial))
            u200))
        (new-avg-multiplier (/ (+ (get average-time-multiplier pattern) time-multiplier) u2))
        (experience-boost (if gave-up u0 u5))
        (tolerance-change (if gave-up 
            (if (> (- (get frustration-tolerance pattern) u1) u1) (- (get frustration-tolerance pattern) u1) u1)
            (if (< (+ (get frustration-tolerance pattern) u1) u10) (+ (get frustration-tolerance pattern) u1) u10)))
    )
        (map-set user-learning-patterns
            { user: user }
            {
                experience-level: (if (< (+ (get experience-level pattern) experience-boost) u100) 
                    (+ (get experience-level pattern) experience-boost) u100),
                completed-tutorials: (if gave-up (get completed-tutorials pattern)
                    (+ (get completed-tutorials pattern) u1)),
                average-time-multiplier: new-avg-multiplier,
                attention-span: (get attention-span pattern),
                prerequisite-discovery-rate: (get prerequisite-discovery-rate pattern),
                frustration-tolerance: tolerance-change,
                learning-speed: (get learning-speed pattern)
            }
        )
        (ok true)
    )
)

;; Update tutorial accuracy based on predictions
(define-private (update-tutorial-accuracy (tutorial-id (string-ascii 256)) (accuracy uint))
    (let (
        (tutorial (unwrap! (map-get? tutorial-metadata { tutorial-id: tutorial-id }) ERR_TUTORIAL_NOT_FOUND))
        (current-accuracy (get accuracy-score tutorial))
        (predictions (get total-predictions tutorial))
        (new-accuracy (if (> predictions u1)
            (/ (+ (* current-accuracy (- predictions u1)) accuracy) predictions)
            accuracy))
    )
        (map-set tutorial-metadata
            { tutorial-id: tutorial-id }
            (merge tutorial {
                accuracy-score: new-accuracy
            })
        )
        (ok true)
    )
)

;; Read-only functions

;; Get tutorial metadata
(define-read-only (get-tutorial-info (tutorial-id (string-ascii 256)))
    (map-get? tutorial-metadata { tutorial-id: tutorial-id })
)

;; Get complexity prediction
(define-read-only (get-complexity-prediction (user principal) (tutorial-id (string-ascii 256)))
    (map-get? complexity-predictions { user: user, tutorial-id: tutorial-id })
)

;; Get user learning pattern
(define-read-only (get-user-pattern (user principal))
    (map-get? user-learning-patterns { user: user })
)

;; Get prerequisite chain
(define-read-only (get-prerequisite-info (base-tutorial (string-ascii 256)) (prerequisite (string-ascii 256)))
    (map-get? prerequisite-chains { base-tutorial: base-tutorial, prerequisite: prerequisite })
)

;; Get platform statistics
(define-read-only (get-platform-complexity-stats)
    {
        total-tutorials: (var-get tutorial-counter),
        total-predictions: (var-get total-predictions),
        global-underestimation-factor: (var-get global-underestimation-factor)
    }
)

;; Generate comprehensive tutorial analysis
(define-read-only (analyze-tutorial-complexity (tutorial-id (string-ascii 256)))
    (let (
        (tutorial (map-get? tutorial-metadata { tutorial-id: tutorial-id }))
    )
        (match tutorial
            tutorial-data
            {
                tutorial-id: tutorial-id,
                claimed-vs-reality-factor: (/ (* (get accuracy-score tutorial-data) u100) u100),
                complexity-rating: (calculate-base-complexity
                    (get claimed-duration tutorial-data)
                    (get difficulty-level tutorial-data)
                    (get prerequisites-count tutorial-data)
                ),
                prerequisite-count: (get prerequisites-count tutorial-data),
                prediction-confidence: (get accuracy-score tutorial-data),
                recommendation: (if (< (get accuracy-score tutorial-data) u30)
                    "High complexity - expect significant time investment"
                    (if (< (get accuracy-score tutorial-data) u60)
                        "Moderate complexity - budget extra time"
                        "Reasonable complexity estimate"
                    )
                )
            }
            {
                tutorial-id: tutorial-id,
                claimed-vs-reality-factor: u0,
                complexity-rating: u0,
                prerequisite-count: u0,
                prediction-confidence: u0,
                recommendation: "Tutorial not found"
            }
        )
    )
)

;; title: tutorial-complexity-underestimation-predictor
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

