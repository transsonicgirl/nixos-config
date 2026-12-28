;;; init.el --- Emacs config, ported from home/nvim -*- lexical-binding: t; -*-

;; Every package below is installed by Nix (programs.emacs.extraPackages in
;; home/transsonicgirl.nix). use-package only configures them; nothing is
;; downloaded at runtime. To add a package: add it to extraPackages, rebuild,
;; then add a use-package block here.

;;; ---------------------------------------------------------------- housekeeping

;; No littering!
(use-package no-littering
  :demand t
  :config
  (no-littering-theme-backups)
  ;; Lockfiles (.#foo) go to var/lock/ instead of next to the edited file.
  (let ((lock-dir (no-littering-expand-var-file-name "lock/")))
    (make-directory lock-dir t)
    (setq lock-file-name-transforms `((".*" ,lock-dir t))))
  ;; The config dir is read-only Nix store symlinks, so the Customize UI must
  ;; write somewhere else.
  (setq custom-file (no-littering-expand-etc-file-name "custom.el"))
  (load custom-file 'noerror 'nomessage))

;; Give more headroom before garbage collection.
(add-hook 'emacs-startup-hook
          (lambda () (setq gc-cons-threshold (* 32 1024 1024))))

;; Make LSP completions faster.
(setq read-process-output-max (* 1024 1024))

(recentf-mode 1)
(savehist-mode 1)
(save-place-mode 1)
(global-auto-revert-mode 1)

;;; ---------------------------------------------------------------- editing basics

;; spacetabs config
;; Auto-indent (RET, `=') uses each mode's own offset, and many default to
;; 2. Set them all to 4. These are defcustoms, so setq before load sticks.

(defconst my/indent-spaces 4)
(setq-default indent-tabs-mode nil
              tab-width my/indent-spaces)
(dolist (var '(c-ts-mode-indent-offset
               nix-ts-mode-indent-offset
               lua-ts-mode-indent-offset
               cmake-ts-mode-indent-offset
               json-ts-mode-indent-offset
               js-indent-level
               typescript-ts-mode-indent-offset
               css-indent-offset
               sh-basic-offset
               fish-indent-offset
               evil-shift-width))
  (set-default var my/indent-spaces))

(global-display-line-numbers-mode 1)
(global-hl-line-mode 1)

(setq scroll-conservatively 101)

(setq use-short-answers t
      ring-bell-function #'ignore)

;;; ---------------------------------------------------------------- look

(set-face-attribute 'default nil :family "IoskeleyMono Nerd Font" :height 120)

(use-package catppuccin-theme
  :demand t
  :custom (catppuccin-flavor 'mocha)
  :config
  (load-theme 'catppuccin t)
  ;; same cursorline colors as the nvim config
  (set-face-attribute 'hl-line nil :background "#313244")
  (set-face-attribute 'line-number-current-line nil
                      :foreground "#cba6f7" :background "#313244" :weight 'bold))

(use-package nerd-icons
  :demand t
  :custom (nerd-icons-font-family "Symbols Nerd Font Mono"))

(use-package doom-modeline
  :demand t
  :config
  (setq display-time-format "%Y-%m-%d %H:%M:%Z")
  (display-time-mode 1)
  (doom-modeline-mode 1))

(use-package indent-bars
  :hook ((prog-mode conf-mode yaml-ts-mode) . indent-bars-mode)
  :custom (indent-bars-treesit-support t))

;;; ---------------------------------------------------------------- evil

(use-package undo-fu)

(use-package evil
  :demand t
  :init
  (setq evil-want-integration t
        evil-want-keybinding nil
        evil-undo-system 'undo-fu)
  :config
  (evil-mode 1))

;; Vim keys in Dired, Magit, help, vterm, the dashboard, etc.
(use-package evil-collection
  :after evil
  :demand t
  :init (setq evil-collection-setup-minibuffer t
              ;; C-t is tab-new everywhere, not xref-pop-marker-stack.
              evil-collection-key-blacklist '("C-t"))
  :config (evil-collection-init))

;; Multiple cursors. evil-collection puts the commands under `g.'
;; (g.a = cursor on every match, g.q = remove all, g.n / g.N = add on next /
;; previous match). C-n / C-p are the vim-visual-multi style shortcuts.
(use-package evil-mc
  :demand t
  :after evil
  :config
  (global-evil-mc-mode 1))

;; Built in since Emacs 30. `SPC' then wait shows the leader map.
(which-key-mode 1)

;;; ---------------------------------------------------------------- completion UI (telescope)

(use-package vertico :demand t :config (vertico-mode 1))

(use-package orderless
  :custom
  (completion-styles '(orderless basic))
  (completion-category-overrides '((file (styles partial-completion)))))

(use-package marginalia :demand t :config (marginalia-mode 1))

(use-package consult
  :defer t
  :init
  ;; LSP references / definitions open in the consult picker
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)
  :config
  ;; consult's default ripgrep args include --search-zip, which decompresses
  ;; archives while searching. Drop it and skip archives entirely.
  (setq consult-ripgrep-args
        (string-replace "--search-zip"
                        ""
                        consult-ripgrep-args)))

;;; ---------------------------------------------------------------- tree-sitter

(setq treesit-font-lock-level 4) 

(use-package treesit-auto
  :demand t
  :custom (treesit-auto-install nil)
  :config
  (treesit-auto-add-to-auto-mode-alist 'all)
  (global-treesit-auto-mode 1))

;;; ---------------------------------------------------------------- C / C++
(setq c-ts-mode-indent-style 'bsd)



;; ClangdSwitchSourceHeader: clangd knows the project layout (include/ vs
;; src/), which `ff-find-other-file' only guesses at.
(defun my/switch-source-header ()
  "Jump between header and source, through clangd when it's running."
  (interactive)
  (if-let* (((eglot-managed-p))
            (uri (jsonrpc-request (eglot-current-server)
                                  :textDocument/switchSourceHeader
                                  (list :uri (eglot-path-to-uri buffer-file-name)))))
      (find-file (eglot-uri-to-path uri))
    (ff-find-other-file)))

;;; ---------------------------------------------------------------- markdown rendering

;; render-markdown.nvim look with scaled headings, images and LaTeX; the
;; renderer lives in lisp/md-render.el. `my/markdown-render-mode' (SPC t m)
;; switches between rendered and source.
(add-to-list 'load-path (expand-file-name "lisp" user-emacs-directory))
(autoload 'my/markdown-render-mode "md-render" nil t)

(use-package markdown-mode
  :defer t
  :custom
  (markdown-fontify-code-blocks-natively t)      ; code blocks use their language's highlighting
  (markdown-enable-math t)
  (markdown-enable-wiki-links t)                 ; Obsidian [[links]]
  (markdown-max-image-size '(800 . 600))
  :config
  ;; Heading sizes, as a user-theme layer on top of catppuccin: the theme's
  ;; heading specs replace markdown-mode's own (`markdown-header-scaling' and
  ;; use-package's :custom-face have no effect).
  (custom-theme-set-faces
   'user
   '(markdown-header-face-1 ((t (:height 1.8 :weight bold))))
   '(markdown-header-face-2 ((t (:height 1.5 :weight bold))))
   '(markdown-header-face-3 ((t (:height 1.3 :weight bold))))
   '(markdown-header-face-4 ((t (:height 1.2 :weight bold))))
   '(markdown-header-face-5 ((t (:height 1.1 :weight bold))))
   '(markdown-header-face-6 ((t (:height 1.05 :weight bold)))))
  :hook (markdown-mode . my/markdown-render-mode))

;; LaTeX math ($...$, $$...$$, \[...\]) rendered to SVG by MathJax. No TeX
;; install needed; the `math-preview' program comes from home.packages.
(use-package math-preview :commands (math-preview-all math-preview-clear-all))

;;; ---------------------------------------------------------------- LSP (eglot, built in)

;; Servers are the same ones nvim uses, installed in modules/dev.nix.
(use-package eglot
  :hook ((prog-mode)
         . eglot-ensure)
  :custom
  (eglot-autoshutdown t)                ; stop the server with its last buffer
  (eglot-events-buffer-config '(:size 0 :format full))
  (eglot-ignored-server-capabilities '(:documentOnTypeFormattingProvider))
  :config
  (add-to-list 'eglot-server-programs
               '((c-ts-mode c++-ts-mode c-mode c++-mode)
                 . ("clangd" "--background-index" "--all-scopes-completion"
                    "--suggest-missing-includes" "--clang-tidy")))
  (add-to-list 'eglot-server-programs '(fish-mode . ("fish-lsp" "start")))
  (add-to-list 'eglot-server-programs
               '((markdown-mode markdown-ts-mode) . ("harper-ls" "--stdio")))
  ;; nvim's default LSP maps. evil-collection binds gr alone to references;
  ;; free it up as a prefix.
  (evil-define-key 'normal eglot-mode-map
    "K" #'eldoc-doc-buffer
    "gr" nil
    "grc" #'recompile
    "gri" #'eglot-find-implementation
    "grt" #'eglot-find-typeDefinition))

;;; ---------------------------------------------------------------- Completions

;; Popup completion (nvim-cmp). C-SPC to open.
(use-package corfu
  :demand t
  :custom
  (corfu-auto nil)
  (corfu-cycle t)
  (corfu-preselect 'prompt)
  :bind (:map corfu-map
              ("C-e" . corfu-quit)
              ("C-f" . corfu-popupinfo-scroll-up)
              ("C-b" . corfu-popupinfo-scroll-down))
  :config
  (global-corfu-mode 1)
  (require 'corfu-popupinfo)
  (corfu-popupinfo-mode 1)
  (evil-define-key 'insert 'global (kbd "C-SPC") #'completion-at-point))

;;; --------------------------------------------------------------- Formatting

(use-package apheleia
  :commands apheleia-format-buffer
  :config
  (setf (alist-get 'python-mode apheleia-mode-alist) '(isort black))
  (setf (alist-get 'python-ts-mode apheleia-mode-alist) '(isort black)))

;;; ---------------------------------------------------------------- dired

(use-package dired
  :custom
  (dired-listing-switches "-alh --group-directories-first")
  (dired-dwim-target t)
  (dired-kill-when-opening-new-dired-buffer t)
  (dired-auto-revert-buffer t)
  :config
  (require 'dired-x))

(use-package nerd-icons-dired :hook (dired-mode . nerd-icons-dired-mode))

;; small dired buffer pinned to the left side for quick browsing
(use-package dired-subtree :after dired)
(use-package dired-sidebar
  :commands dired-sidebar-toggle-sidebar
  :custom
  (dired-sidebar-theme 'nerd-icons)
  (dired-sidebar-should-follow-file t))

;;; ---------------------------------------------------------------- git

(use-package magit :commands (magit-status magit-commit-create magit-blame-addition
                              magit-log-current magit-push magit-pull))

;; gitsigns: hunk markers in the fringe, kept in sync with magit
(use-package diff-hl
  :demand t
  :config
  (global-diff-hl-mode 1)
  (require 'diff-hl-flydiff)
  (diff-hl-flydiff-mode 1)
  (unless (display-graphic-p)
    (require 'diff-hl-margin)
    (diff-hl-margin-mode 1))
  (add-hook 'magit-pre-refresh-hook #'diff-hl-magit-pre-refresh)
  (add-hook 'magit-post-refresh-hook #'diff-hl-magit-post-refresh))

;;; ---------------------------------------------------------------- dashboard (alpha)

(use-package dashboard
  :demand t
  :config
  (setq dashboard-startup-banner (expand-file-name "banner.txt" user-emacs-directory)
        dashboard-banner-logo-title nil
        dashboard-center-content t
        dashboard-vertically-center-content t
        dashboard-display-icons-p t
        dashboard-icon-type 'nerd-icons
        dashboard-set-heading-icons t
        dashboard-set-file-icons t
        dashboard-projects-backend 'project-el
        dashboard-items '((recents . 5) (projects . 5))
        dashboard-navigator-buttons
        `(((,(nerd-icons-mdicon "nf-md-file_search") " Find file" "SPC f f"
            (lambda (&rest _) (consult-fd)))
           (,(nerd-icons-mdicon "nf-md-text_search") " Ripgrep" "SPC f g"
            (lambda (&rest _) (consult-ripgrep)))
           (,(nerd-icons-mdicon "nf-md-history") " Recent" "SPC f r"
            (lambda (&rest _) (consult-recent-file)))
           (,(nerd-icons-mdicon "nf-md-exit_run") " Quit" "save all and exit"
            (lambda (&rest _) (save-buffers-kill-terminal)))))
        dashboard-startupify-list '(dashboard-insert-banner
                                    dashboard-insert-newline
                                    dashboard-insert-navigator
                                    dashboard-insert-newline
                                    dashboard-insert-items
                                    dashboard-insert-newline
                                    dashboard-insert-init-info))
  (set-face-attribute 'dashboard-text-banner nil :foreground "#cba6f7")
  (dashboard-setup-startup-hook)
  ;; also show it in new emacsclient frames
  (setq initial-buffer-choice (lambda () (get-buffer-create dashboard-buffer-name))))

;;; ---------------------------------------------------------------- claude code

(use-package claude-code
  :commands (claude-code-run claude-code-transient claude-code-get-buffer))

;; Open the session in a right-hand panel at 30% width, like claude-code.nvim.
(add-to-list 'display-buffer-alist
             '("\\`\\*claude:"
               (display-buffer-in-side-window)
               (side . right)
               (window-width . 0.3)))

(defun my/claude-toggle ()
  "Show, hide, or start Claude Code for the current project."
  (interactive)
  (require 'claude-code)
  (let* ((buf (claude-code-get-buffer))
         (win (and buf (get-buffer-window buf))))
    (cond (win (delete-window win))
          (buf (pop-to-buffer buf))
          (t (claude-code-run)))))

(keymap-global-set "C-," #'my/claude-toggle)

;;; ---------------------------------------------------------------- terminal

;; SPC t t: one vterm (fish) per folder, in a bottom panel at 30% height.
;; Pin fish rather than inheriting $SHELL, which depends on how Emacs started.
(setq vterm-shell "fish")
(add-to-list 'display-buffer-alist
             '("\\`\\*vterm: "
               (display-buffer-in-side-window)
               (side . bottom)
               (window-height . 0.3)))

(defun my/vterm-toggle ()
  "Hide the terminal panel, or open a terminal in the current buffer's folder.
Reuses that folder's terminal if one is already running."
  (interactive)
  (if-let* ((win (seq-find (lambda (w) (string-prefix-p "*vterm: " (buffer-name (window-buffer w))))
                           (window-list))))
      (delete-window win)
    (let* ((name (format "*vterm: %s*" (abbreviate-file-name default-directory)))
           (buf (get-buffer name)))
      (if buf (pop-to-buffer buf) (vterm-other-window name))
      (evil-insert-state))))

;;; ---------------------------------------------------------------- keys

;; prog mode
(keymap-set prog-mode-map "RET" #'default-indent-new-line)

;; tab controls
(evil-define-key 'normal 'global
  "]t" #'tab-bar-switch-to-next-tab
  "[t" #'tab-bar-switch-to-prev-tab
  (kbd "C-t") #'tab-new
  ;; gitsigns hunk navigation
  "]c" #'diff-hl-next-hunk
  "[c" #'diff-hl-previous-hunk
  "gr" #'recompile)

;; SPC leader in normal/visual/motion; M-SPC reaches it from insert mode.
(use-package general
  :demand t
  :config
  (general-create-definer my/leader
    :states '(normal visual motion)
    :keymaps 'override
    :prefix "SPC"
    :global-prefix "M-SPC")

  (my/leader
    "a"  '(dashboard-open :wk "dashboard")
    "v"  '(split-window-right :wk "vertical split")
    "n"  '(dired-sidebar-toggle-sidebar :wk "file sidebar")
    "d"  '(dired-jump :wk "dired here")
    "e"  '(flymake-show-buffer-diagnostics :wk "diagnostics")
    "s"  '(my/switch-source-header :wk "switch .h/.cpp")
    "?"  '(which-key-show-major-mode :wk "mode keys")

    "f"  '(:ignore t :wk "find")
    "ff" '(consult-fd :wk "files")
    "fg" '(consult-ripgrep :wk "ripgrep")
    "fb" '(consult-buffer :wk "buffers")
    "fr" '(consult-recent-file :wk "recent files")
    "fh" '(describe-symbol :wk "help")
    ;; same searches, but ask which directory to search first
    "fF" '((lambda () (interactive) (consult-fd t)) :wk "files in dir...")
    "fG" '((lambda () (interactive) (consult-ripgrep t)) :wk "ripgrep in dir...")

    "g"  '(:ignore t :wk "git / lsp")
    "gg" '(magit-status :wk "status")
    "gc" '(magit-commit-create :wk "commit")
    "gb" '(magit-blame-addition :wk "blame")
    "gl" '(magit-log-current :wk "log")
    "gp" '(magit-push :wk "push")
    "gP" '(magit-pull :wk "pull")
    "gd" '(eglot-find-declaration :wk "goto declaration")
    "gD" '(xref-find-definitions :wk "goto definition")
    "gf" '(apheleia-format-buffer :wk "format buffer")

    "h"  '(:ignore t :wk "hunks")
    "hs" '(diff-hl-stage-current-hunk :wk "stage hunk")
    "hr" '(diff-hl-revert-hunk :wk "reset hunk")
    "hp" '(diff-hl-show-hunk :wk "preview hunk")

    "t"  '(:ignore t :wk "terminal / toggles")
    "tt" '(my/vterm-toggle :wk "toggle terminal")
    "tm" '(my/markdown-render-mode :wk "markdown render")

    "c"  '(:ignore t :wk "claude")
    "cc" '(my/claude-toggle :wk "toggle")
    "cm" '(claude-code-transient :wk "menu")))

;;; init.el ends here
