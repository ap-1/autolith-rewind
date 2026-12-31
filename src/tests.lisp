(in-package #:autolith-rewind)

(defun call-with-test-configuration (function)
  (let ((root (uiop:ensure-directory-pathname
               (format nil "~Aautolith-rewind-~A" (uiop:temporary-directory) (make-identifier)))))
    (flet ((path (name)
             (merge-pathnames name root)))
      (unwind-protect
           (funcall function (autolith::configuration-create
                              :config-root       (path "config/")
                              :data-root         (path "data/")
                              :state-root        (path "state/")
                              :cache-root        (path "cache/")
                              :working-directory (uiop:temporary-directory)))
        (uiop:delete-directory-tree root :validate t :if-does-not-exist ':ignore)))))

(defun say (conversation text)
  (autolith::conversation-append-user-message conversation text))

(defun context-texts (conversation)
  (mapcar #'autolith::item-text (conversation-input-items conversation)))

(defun reload (conversation)
  (conversation-load-snapshot (conversation-pathname conversation)))

(defun run-tests ()
  (call-with-test-configuration
   (lambda (configuration)
     (let ((conversation (conversation-create configuration)))
       (say conversation "one")
       (say conversation "two")
       (say conversation "three")
       (rewind-conversation conversation 1)
       (say conversation "four")
       (assert (equal (context-texts (reload conversation)) '("one" "four")))
       (assert (equal (loop for (sequence depth node) in (multiple-value-call #'tree-rows (read-tree conversation))
                            collect (list sequence depth (and node (node-text node))))
                      '((0 0 "one") (1 1 "two") (2 1 "three") (3 1 nil) (4 0 "four"))))
       ;; Go back to the branch that was left.
       (rewind-conversation conversation 3)
       (assert (equal (path-ranges (conversation-pathname conversation))
                      `((6 . ,most-positive-fixnum) (0 . 3))))
       (let ((fork (autolith::conversation-load-by-id
                    configuration (fork-conversation conversation configuration ':ask))))
         (assert (equal (context-texts fork) '("one" "two" "three"))))
       (rewind-conversation conversation 0)
       (assert (null (context-texts (reload conversation)))))))
  t)
