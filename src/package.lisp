(defpackage #:autolith-rewind
  (:use #:cl)
  (:import-from #:alexandria
                #:ensure-gethash)
  (:import-from #:clinker-transcript
                #:reconcile-items
                #:reconciliation-items)
  (:import-from #:sexp-store
                #:log-transform)
  (:import-from #:autolith
                ;; conversations
                #:conversation--apply-record
                #:conversation--from-header
                #:conversation--map-segment-records
                #:conversation--map-storage-records
                #:conversation--map-window-segment
                #:conversation--peek-segment-header
                #:conversation--project-record
                #:conversation-append-lock
                #:conversation-append-record
                #:conversation-chunk-pathname
                #:conversation-chunk-start-sequence
                #:conversation-compaction--commit
                #:conversation-compaction--repair-output
                #:conversation-compaction--repaired-output-p
                #:conversation-compaction--serialize-item
                #:conversation-create
                #:conversation-created-at
                #:conversation-delete-artifacts
                #:conversation-delete-history
                #:conversation-identifier
                #:conversation-image-artifact-root
                #:conversation-inbox-p
                #:conversation-input-items
                #:conversation-latest-goal-record
                #:conversation-load-snapshot
                #:conversation-next-sequence
                #:conversation-pathname
                #:conversation-persisted-p
                #:conversation-projection
                #:conversation-storage-active-pathname
                #:conversation-storage-pathnames
                #:conversation-title-normalize
                #:conversation-transcript-tail
                #:conversation-transcript-tail-octets
                #:deque-clear
                #:goal->record
                #:log-map
                #:resource-observation-state-prune
                #:with-recursive-lock-held
                ;; channels
                #:application-configuration
                #:application-conversation
                #:application-permission-mode
                #:permissions-save-channel-mode
                #:world-register-conversation
                ;; turns
                #:application-clients-await-work
                #:application-clients-make-work-pool
                #:application-clients-submit-work
                #:application-input-controller
                #:application-input-controller-enqueue-boundary-work
                #:application-input-controller-goal-input-pending-p
                #:application-input-controller-interrupt-turn
                #:application-input-controller-main-thread
                #:application-input-controller-turn-observation
                #:job-pool-close
                #:make-lock
                ;; clients
                #:application-clients-publish-state
                #:application-command-create
                #:application-evaluate-on-client
                #:application-interaction-await
                #:application-interaction-close
                #:application-interaction-open
                #:application-present-document
                #:application-transcript--publish
                #:application-transcript-reset
                #:bounded-string
                #:client-evaluation-error
                #:document-line
                #:make-identifier
                #:register-application-command
                #:sanitize-text)
  (:export #:activate
           #:run-tests))
