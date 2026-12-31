(in-package #:autolith-rewind)

(defun rewind-target (record)
  (and (eq (first record) ':summary)
       (getf (getf (rest record) :rewind) :after)))

;;;; -- The current path --

(defvar *segment-targets* (make-hash-table :test #'equal :synchronized t))

(defun segment-target (pathname)
  (ensure-gethash (namestring pathname) *segment-targets*
                  (block nil
                    (log-map (lambda (record)
                               ;; Only the first record after the header can be a rewind.
                               (unless (eq (first record) ':conversation)
                                 (return (rewind-target record))))
                             pathname)
                    nil)))

(defun path-ranges (pathname)
  "Return the (FIRST . LAST) sequence ranges on the current path."
  (loop with end = most-positive-fixnum
        for segment in (reverse (conversation-storage-pathnames pathname))
        for start = (conversation-chunk-start-sequence segment)
        for target = (segment-target segment)
        when (and target (<= start end))
          collect (cons start end) into ranges
          and do (setf end target)
        finally (return (append ranges (list (cons 0 end))))))

(defun install-history-filter ()
  (sb-int:encapsulate 'conversation--map-window-segment 'rewind
                      (lambda (function pathname segment visit &rest arguments)
                        (let ((ranges (path-ranges pathname)))
                          (apply function pathname segment
                                 (lambda (record)
                                   (when (loop with sequence = (getf (rest record) :seq)
                                               for (first . last) in ranges
                                               thereis (<= first sequence last))
                                     (funcall visit record)))
                                 arguments)))))

(defun remove-history-filter ()
  (sb-int:unencapsulate 'conversation--map-window-segment 'rewind))

;;;; -- Rewinding --

(defun conversation-at (conversation sequence)
  (let* ((pathname (conversation-pathname conversation))
         (segments (conversation-storage-pathnames pathname))
         (segment  (or (find-if (lambda (start) (<= start sequence)) segments
                                :key #'conversation-chunk-start-sequence :from-end t)
                       (first segments)))
         (snapshot (conversation--from-header pathname segment (conversation--peek-segment-header segment))))
    (block replay
      (conversation--map-segment-records
       pathname segment
       (lambda (record)
         (when (> (getf (rest record) :seq) sequence)
           (return-from replay))
         (conversation--apply-record snapshot record))))
    snapshot))

(defun context-rows (snapshot)
  (let ((plan (reconcile-items (conversation-input-items snapshot)
                               :preserve-order-p t
                               :repaired-output-p #'conversation-compaction--repaired-output-p)))
    (mapcar (lambda (item)
              (conversation-compaction--serialize-item (conversation-projection snapshot) item))
            ;; The turn may have stopped between a tool call and its output.
            (reconciliation-items plan :repair-output #'conversation-compaction--repair-output))))

(defun rewind-conversation (conversation sequence)
  (with-recursive-lock-held ((conversation-append-lock conversation))
    (let* ((snapshot   (conversation-at conversation sequence))
           (next       (conversation-next-sequence conversation))
           (properties (list :content       "The user went back to this point in the conversation."
                             :rewind        (list :after sequence)
                             :through-seq   (1- next)
                             :cutoff-seq    (1- next)
                             :carry-forward (context-rows snapshot))))
      ;; Catch a bad record before it gets written to the log.
      (conversation--project-record ':summary snapshot (list* :seq next properties))
      (conversation-compaction--commit conversation (cons ':summary properties) (conversation-projection snapshot))
      ;; Keep rewound messages from showing up when the channel is reopened.
      (deque-clear (conversation-transcript-tail conversation))
      (setf (conversation-transcript-tail-octets conversation) 0)
      (resource-observation-state-prune conversation)))
  nil)

;; Without the lode, the model also sees the :content text.
(defmethod conversation--project-record :around ((kind (eql ':summary)) conversation properties)
  (multiple-value-prog1 (call-next-method)
    (when (rewind-target (cons kind properties))
      (setf (conversation-input-items conversation)
            (rest (conversation-input-items conversation))))))

;;;; -- The tree --

(defstruct node
  (sequence 0)
  (text "")
  (images nil)
  (parent nil)
  ;; where the conversation last left this message for another branch
  (end nil)
  ;; newest first
  (children nil))

(defun user-message-p (record)
  (and (eq (first record) ':message)
       (eq (getf (rest record) :role) ':user)
       (not (getf (rest record) :automatic-p))
       (stringp (getf (rest record) :content))))

(defun read-tree (conversation)
  "Return the root node and the newest message on the current path."
  (let* ((root (make-node))
         (tip  root)
         (tips (list (cons 0 root))))
    (when (conversation-persisted-p conversation)
      (conversation--map-storage-records
       (conversation-pathname conversation)
       (lambda (record)
         (let ((sequence (getf (rest record) :seq))
               (target   (rewind-target record)))
           (cond
             (target
              (setf (node-end tip) (1- sequence))
              (setf tip (rest (find-if (lambda (entry) (<= (first entry) target)) tips)))
              (push (cons sequence tip) tips))
             ((user-message-p record)
              (let ((node (make-node :sequence sequence
                                     :text     (getf (rest record) :content)
                                     :images   (getf (rest record) :images)
                                     :parent   tip)))
                (push node (node-children tip))
                (setf tip node)
                (push (cons sequence tip) tips))))))))
    (values root tip)))

(defun tree-rows (root tip)
  "Return (SEQUENCE DEPTH NODE) rows for the picker, where choosing a row rewinds to SEQUENCE.
NODE is NIL for the end of a branch."
  (let ((path (loop for node = tip then (node-parent node) while node collect node))
        (rows nil))
    (labels ((add (node depth)
               (push (list (1- (node-sequence node)) depth node) rows)
               (walk node depth))
             (walk (node depth)
               (let* ((children (node-children node))
                      (main     (unless (eq node tip)
                                  (or (find-if (lambda (child) (member child path)) children)
                                      (first children)))))
                 (dolist (child (reverse (remove main children)))
                   (add child (1+ depth)))
                 (cond
                   (main
                    (add main depth))
                   ((not (or children (eq node tip)))
                    (push (list (node-end node) depth nil) rows))))))
      (walk root 0))
    (nreverse rows)))
