(in-package #:autolith-rewind)

(defun fork-title (title)
  (when title
    (if (uiop:string-prefix-p "Fork: " title)
        title
        (conversation-title-normalize (format nil "Fork: ~A" title)))))

(defun plist-with (plist &rest replacements)
  "Return a copy of PLIST with the REPLACEMENTS for keys it already has."
  (loop for (key value) on plist by #'cddr
        for replacement = (member key replacements)
        append (list key (if replacement (second replacement) value))))

(defun fork-form (form identifier created-at)
  (destructuring-bind (kind . properties) form
    (cons kind
          (case kind
            (:conversation
             (plist-with properties
                         :id identifier :created-at created-at
                         :title (fork-title (getf properties :title))
                         :parent nil :agent-name nil
                         ;; Pending input and events belong to the original.
                         :pending-input-identifiers nil :pending-async-lisp-events nil))
            (:title
             (plist-with properties :value (fork-title (getf properties :value))))
            (:summary
             (plist-with properties
                         :title (fork-title (getf properties :title))
                         :unfinished-work nil))
            (:native-compaction
             (plist-with properties :unfinished-work nil))
            (otherwise
             properties)))))

(defun copy-images (conversation fork)
  (let ((source (conversation-image-artifact-root conversation))
        (target (conversation-image-artifact-root fork)))
    (when (uiop:directory-exists-p source)
      (ensure-directories-exist target :mode #o700)
      (dolist (file (uiop:directory-files source))
        (let ((copy (merge-pathnames (file-namestring file) target)))
          (uiop:copy-file file copy)
          (sb-posix:chmod copy #o400))))))

(defun copy-segments (conversation fork)
  (with-recursive-lock-held ((conversation-append-lock conversation))
    (dolist (segment (conversation-storage-pathnames (conversation-pathname conversation)))
      (let ((target (conversation-chunk-pathname (conversation-pathname fork)
                                                 (conversation-chunk-start-sequence segment))))
        (ensure-directories-exist target)
        (log-transform segment target
                       (lambda (form)
                         (values (fork-form form (conversation-identifier fork) (conversation-created-at fork))
                                 t)))))
    (1- (conversation-next-sequence conversation))))

(defun fork-conversation (conversation configuration permission-mode)
  (let* ((fork       (conversation-create configuration))
         (identifier (conversation-identifier fork))
         (done-p     nil))
    (unwind-protect
         (progn
           (copy-images conversation fork)
           (let ((sequence (copy-segments conversation fork))
                 (copy     (conversation-load-snapshot (conversation-pathname fork))))
             (conversation-append-record copy (list ':fork
                                                    :conversation (conversation-identifier conversation)
                                                    :sequence     sequence))
             (when (conversation-latest-goal-record copy)
               (conversation-append-record copy (goal->record nil)))
             (permissions-save-channel-mode configuration (conversation-pathname copy)
                                            (conversation-created-at copy) :mode permission-mode)
             (world-register-conversation configuration copy))
           (setf done-p t)
           identifier)
      (unless done-p
        (when (conversation-storage-active-pathname (conversation-pathname fork))
          (conversation-delete-history configuration identifier))
        (conversation-delete-artifacts configuration identifier)))))
