(in-package #:autolith-rewind)

(defun notify (application text &optional (level ':info))
  (application-present-document application (document-line text :level level)))

;;;; -- Terminal client --

(defun call-client (application function &rest arguments)
  (let ((form (cons function (mapcar (lambda (argument) (list 'quote argument)) arguments))))
    (handler-case
        (progn
          (application-evaluate-on-client
           application
           (list (with-standard-io-syntax
                   (let ((*print-readably* nil))
                     (prin1-to-string form)))))
          t)
      (client-evaluation-error () nil))))

(defun refresh-transcript (application)
  (application-transcript-reset application)
  ;; Clients start over when an append does not match a stream they know.
  (application-transcript--publish application (list :op          ':append
                                                     :id          (make-identifier)
                                                     :offset      0
                                                     :text        ""
                                                     :retain-from 0))
  (application-clients-publish-state application))

(defun pick (application title choices default-id)
  ;; Terminals only accept approval and restart pickers from the server.
  (let ((interaction (application-interaction-open
                      application
                      :kind          ':restart
                      :title         title
                      :content       (list :choices choices :default-id default-id
                                           :search-p t :visible-count 15
                                           :hint "")
                      :actions       '((:id :choose :label "Choose") (:id :cancel :label "Cancel"))
                      :answer-schema '((:action :choose :schema (:type :string))
                                       (:action :cancel :schema (:type :null))))))
    (if interaction
        (unwind-protect
             (multiple-value-bind (action id) (application-interaction-await interaction)
               (and (eq action ':choose) id))
          (application-interaction-close interaction))
        (notify application "This needs an attached terminal." ':error))))

;;;; -- Commands --

(defun call-between-turns (application function)
  "Call FUNCTION on the channel thread, stopping a running turn first."
  (let ((controller (application-input-controller application)))
    (if (eq sb-thread:*current-thread* (application-input-controller-main-thread controller))
        (funcall function)
        (let ((pool (application-clients-make-work-pool "Rewind")))
          (unwind-protect
               (let ((work (application-input-controller-enqueue-boundary-work
                            controller
                            (lambda ()
                              (application-clients-submit-work
                               pool (lambda (work) (declare (ignore work)) (funcall function))))
                            :admission-lock (make-lock "Rewind")
                            :admit-p        (constantly t))))
                 (unless work
                   (error "The channel is stopping."))
                 (let ((token (nth-value 1 (application-input-controller-turn-observation controller))))
                   (when token
                     (application-input-controller-interrupt-turn
                      controller token :route-valid-p (constantly t))))
                 (application-clients-await-work controller work))
            (job-pool-close pool))))))

(defun row-id (row)
  (princ-to-string (first row)))

(defun row-choice (row)
  (destructuring-bind (sequence depth node) row
    (declare (ignore sequence))
    (list :id    (row-id row)
          :label (format nil "~{~A~}~A" (make-list depth :initial-element "│ ")
                         (if node
                             (bounded-string (sanitize-text (node-text node) :single-line-p t) :limit 120)
                             "(end of branch)"))
          ;; The picker shows :name as a description after the label.
          :name  "")))

(defun go-to-row (application row)
  (destructuring-bind (sequence depth node) row
    (declare (ignore depth))
    (let ((conversation (application-conversation application)))
      (call-between-turns application (lambda () (rewind-conversation conversation sequence)))
      ;; Restore the draft before the refresh drops the client's evaluator.
      (let ((restored-p
              (or (null node)
                  (call-client application 'restore-draft
                               (node-text node)
                               (loop with root = (conversation-image-artifact-root conversation)
                                     for image in (node-images node)
                                     collect (namestring (merge-pathnames (getf image :artifact) root)))))))
        (refresh-transcript application)
        (unless restored-p
          (notify application "Could not put the message back in the input box. Press Up to recall it."
                  ':warning))))))

(defun tree-command (application)
  (multiple-value-bind (root tip) (read-tree (application-conversation application))
    (let ((rows (tree-rows root tip)))
      (cond
        ((null rows)
         (notify application "There is nothing to go back to yet."))
        ((application-input-controller-goal-input-pending-p (application-input-controller application))
         (notify application "Send or remove your queued messages first." ':warning))
        (t
         (let* ((current (find tip rows :key #'third))
                (id      (pick application "go back to" (mapcar #'row-choice rows)
                               (and current (row-id current))))
                (row     (find id rows :key #'row-id :test #'equal)))
           (when row
             (go-to-row application row)))))))
  ':continue)

(defun fork-command (application)
  (let ((conversation (application-conversation application)))
    (cond
      ((conversation-inbox-p conversation)
       (notify application "The inbox cannot be forked." ':warning))
      ((not (conversation-persisted-p conversation))
       (notify application "There is nothing to fork yet."))
      (t
       (let ((identifier (fork-conversation conversation
                                            (application-configuration application)
                                            (application-permission-mode application))))
         (notify application (format nil "Forked to channel ~A." identifier))
         (call-client application 'switch-channel identifier)))))
  ':continue)

(defun register-command (name handler &rest properties)
  (register-application-command
   (apply #'application-command-create
          :definition-name   handler
          :name              name
          :handler           (fdefinition handler)
          :busy-behavior     ':execute
          :terminal-behavior ':shared
          :help-topic        ':conversations
          properties)))

(defun activate (context)
  (declare (ignore context))
  (install-history-filter)
  (register-command "tree" 'tree-command
                    :aliases     '("rewind")
                    :description "go back to an earlier message or another branch"
                    :tip         "goes back to an earlier message and keeps the old path as a branch.")
  (register-command "fork" 'fork-command
                    :description "copy this conversation into a new channel"
                    :tip         "copies this conversation into a new channel and opens it.")
  #'remove-history-filter)
