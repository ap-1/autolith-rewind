(asdf:defsystem "autolith-rewind"
  :description "Rewind, fork, and browse conversation trees in Autolith."
  :version "0.1.0"
  :defsystem-depends-on ("autolith-asdf")
  :class "autolith-asdf:system"
  :activate "autolith-rewind:activate"
  :depends-on ("autolith" "uiop")
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "history")
               (:file "fork")
               (:file "commands"))
  :in-order-to ((asdf:test-op (asdf:test-op "autolith-rewind/tests"))))

(asdf:defsystem "autolith-rewind/tests"
  :depends-on ("autolith-rewind")
  :pathname "src"
  :components ((:file "tests"))
  :perform (asdf:test-op (operation component)
             (declare (ignore operation component))
             (uiop:symbol-call '#:autolith-rewind '#:run-tests)))
