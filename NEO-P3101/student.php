<!doctype html>
<html lang="en">
<head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <meta name="theme-color" content="#111827">
    <title>Join · ClassQuiz</title>
    <link rel="stylesheet" href="assets/style.css">
</head>
<body data-page="student">
    <header class="topbar">
        <a class="brand" href="student.php" aria-label="ClassQuiz student home">
            <span class="brand-mark">CQ</span>
            <span>ClassQuiz <small>STUDENT ROOM</small></span>
        </a>
        <a class="button button-quiet" href="host.php">Host page</a>
    </header>

    <main class="student-shell">
        <section id="join-panel" class="panel join-panel">
            <div class="eyebrow">WELCOME TO CLASS</div>
            <h1>Join the quiz.</h1>
            <p class="muted">Pick a nickname your teacher will recognize. You’ll be taken to the room and can wait there until the quiz begins.</p>
            <div id="join-notice" class="notice hidden" role="status"></div>
            <form id="join-form" class="stack-form">
                <label for="nickname">Your nickname</label>
                <input id="nickname" name="nickname" maxlength="32" autocomplete="nickname" placeholder="e.g. Alex" required>
                <button class="button button-primary" type="submit">Join the room <span aria-hidden="true">→</span></button>
            </form>
            <p class="hint">Use one device and browser tab for the whole quiz so your answers stay connected to your name.</p>
        </section>

        <section id="student-room" class="hidden">
            <div class="student-welcome">
                <div>
                    <div class="eyebrow">YOU’RE IN THE ROOM</div>
                    <h1 id="student-title">Classroom Quiz</h1>
                    <p class="muted">Playing as <strong id="student-name"></strong></p>
                </div>
                <span class="phase-badge" id="student-phase">Waiting</span>
            </div>
            <div id="student-notice" class="notice hidden" role="status"></div>
            <section class="panel student-content" id="student-content"></section>
        </section>
    </main>
    <script src="assets/app.js" defer></script>
</body>
</html>
