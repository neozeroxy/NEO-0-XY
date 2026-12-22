<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="theme-color" content="#111827">
    <title>Host · ClassQuiz</title>
    <link rel="stylesheet" href="assets/style.css">
</head>
<body data-page="host">
    <header class="topbar">
        <a class="brand" href="host.php" aria-label="ClassQuiz host home">
            <span class="brand-mark">CQ</span>
            <span>ClassQuiz <small>HOST DESK</small></span>
        </a>
        <nav class="topbar-actions">
            <a class="button button-quiet" href="student.php" target="_blank" rel="noopener">Open student page ↗</a>
            <button class="button button-quiet hidden" id="logout-button" type="button">Sign out</button>
        </nav>
    </header>

    <main class="page-shell">
        <section class="login-panel panel hidden" id="login-panel">
            <div class="eyebrow">HOST ACCESS</div>
            <h1>Welcome to your host desk.</h1>
            <p class="muted">Sign in to prepare questions, start the quiz, and follow your class results.</p>
            <div id="login-notice" class="notice hidden" role="status"></div>
            <form id="login-form" class="stack-form">
                <label for="host-password">Host password</label>
                <input id="host-password" name="password" type="password" autocomplete="current-password" required>
                <button class="button button-primary" type="submit">Sign in <span aria-hidden="true">→</span></button>
            </form>
            <p class="hint">Set your password in <code>config.php</code> before opening the host page on your network.</p>
        </section>

        <div id="host-app" class="hidden">
            <section class="hero-row">
                <div>
                    <div class="eyebrow">YOUR CLASSROOM, YOUR QUIZ</div>
                    <h1>Host desk</h1>
                    <p class="muted">Build your questions, open the room, and watch answers arrive.</p>
                </div>
                <span class="phase-badge" id="phase-badge">Loading…</span>
            </section>

            <div id="notice" class="notice hidden" role="status"></div>
            <section class="summary-grid" id="summary-grid" aria-label="Class statistics"></section>

            <div class="host-layout">
                <section class="panel editor-panel">
                    <div class="section-heading">
                        <div>
                            <div class="eyebrow">QUIZ BUILDER</div>
                            <h2>Questions</h2>
                        </div>
                        <span class="muted small" id="question-count"></span>
                    </div>
                    <label class="field-label" for="quiz-title">Quiz title</label>
                    <input id="quiz-title" class="title-input" maxlength="80" placeholder="e.g. Science revision">
                    <div id="question-list" class="question-list"></div>
                    <div class="editor-footer">
                        <button class="button button-quiet" id="add-question" type="button">＋ Add question</button>
                        <button class="button button-primary" id="save-quiz" type="button">Save questions</button>
                    </div>
                    <p class="hint">One correct answer per question. You can edit and reorder by removing questions and adding them again before launch.</p>
                </section>

                <aside class="right-column">
                    <section class="panel control-panel">
                        <div class="eyebrow">ROOM CONTROL</div>
                        <h2 id="control-title">Waiting for your questions</h2>
                        <p class="muted" id="control-description">Students can register while you prepare. Launch when everyone is ready.</p>
                        <div class="control-actions">
                            <button class="button button-primary button-wide" id="launch-button" type="button">Launch quiz</button>
                            <button class="button button-quiet" id="previous-button" type="button">← Previous</button>
                            <button class="button button-primary" id="advance-button" type="button">Next question →</button>
                            <button class="button button-danger button-wide" id="reset-button" type="button">Reset for a new class</button>
                        </div>
                    </section>
                    <section class="panel participants-panel">
                        <div class="section-heading">
                            <div>
                                <div class="eyebrow">LIVE CLASS</div>
                                <h2>Students</h2>
                            </div>
                            <span class="count-pill" id="student-count">0</span>
                        </div>
                        <div id="participants-list" class="participants-list"></div>
                    </section>
                </aside>
            </div>

            <section class="panel results-panel">
                <div class="section-heading">
                    <div>
                        <div class="eyebrow">ANSWER BREAKDOWN</div>
                        <h2>Class results</h2>
                    </div>
                    <span class="muted small">Updates automatically</span>
                </div>
                <div id="results-table-wrap" class="table-wrap"></div>
            </section>
            <p class="page-footnote">For this class session, save your work on this computer. Quiz and answer data stay in this project folder.</p>
        </div>
    </main>
    <script src="assets/app.js" defer></script>
</body>
</html>
