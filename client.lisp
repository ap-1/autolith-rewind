;; Load this from tui.lisp.

(defpackage #:autolith-rewind
  (:use #:cl)
  (:import-from #:autolith
                #:channel-subscription-attachment-ready
                #:channel-view
                #:channel-view--finish
                #:channel-view-interaction--show-picker
                #:channel-view-interaction-descriptor
                #:channel-view-interaction-picker
                #:channel-view-read-only-p
                #:channel-view-ui
                #:input-port-apply
                #:input-port-turn-active-p
                #:line-editor-text
                #:terminal-ui
                #:terminal-ui-dispatch-event
                #:terminal-ui-editor
                #:terminal-ui-image-attachments
                #:terminal-ui-lisp-input-p
                #:terminal-ui-selector-hint
                #:terminal-ui-selector-title
                #:terminal-ui-set-input
                #:user-message-input-create))

(in-package #:autolith-rewind)

(defvar *view* nil)

(defmethod channel-subscription-attachment-ready :after ((view channel-view) cut connection-id)
  (declare (ignore cut connection-id))
  (unless (channel-view-read-only-p view)
    (setf *view* view)))

;;;; -- Called by the server --

(defun restore-draft (text images)
  (terminal-ui-set-input (channel-view-ui *view*)
                         (user-message-input-create :text text :image-pathnames (mapcar #'pathname images)))
  nil)

(defun switch-channel (identifier)
  (channel-view--finish *view* (list ':switch :session-id identifier)))

;;;; -- Search --

;; Show the search text in place of the tree's empty hint.
(sb-int:encapsulate 'channel-view-interaction--show-picker 'rewind
                    (lambda (function ui entry)
                      (funcall function ui entry)
                      (when (equal (terminal-ui-selector-hint ui) "")
                        (setf (terminal-ui-selector-title ui)
                              (getf (channel-view-interaction-descriptor entry) :title)
                              (terminal-ui-selector-hint ui)
                              (clinedi:selection-session-query (channel-view-interaction-picker entry))))
                      nil))

;;;; -- Double escape --

(defparameter *double-escape-seconds* 0.5)

(defvar *last-escape* nil)

(defun idle-and-empty-p (ui view)
  (not (or (channel-view-read-only-p view)
           (input-port-turn-active-p view)
           (terminal-ui-lisp-input-p ui)
           (terminal-ui-image-attachments ui)
           (plusp (length (line-editor-text (terminal-ui-editor ui)))))))

(defmethod terminal-ui-dispatch-event :around ((ui terminal-ui) (view channel-view) (event (eql ':escape)))
  (let ((now    (get-internal-real-time))
        (idle-p (idle-and-empty-p ui view)))
    (cond
      ((and idle-p *last-escape*
            (< (- now *last-escape*) (* *double-escape-seconds* internal-time-units-per-second)))
       (setf *last-escape* nil)
       (input-port-apply view ':command "(tree)")
       nil)
      (t
       (setf *last-escape* (and idle-p now))
       (call-next-method)))))
