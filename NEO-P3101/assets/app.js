// Shared browser code for the host and student pages.
(() => {
    const page = document.body.dataset.page;
    const byId = (id) => document.getElementById(id);
    const studentTokenKey = 'classquiz-student-token';

    async function request(action, { method = 'GET', body = null, query = '' } = {}) {
        const url = `api.php?action=${encodeURIComponent(action)}${query}`;
        const response = await fetch(url, {
            method,
            headers: body === null ? {} : { 'Content-Type': 'application/json' },
            body: body === null ? undefined : JSON.stringify(body),
            credentials: 'same-origin',
            cache: 'no-store',
        });
        const result = await response.json();
        if (!response.ok) {
            const error = new Error(result.error || 'The request could not be completed.');
            error.status = response.status;
            throw error;
        }
        return result;
    }

    function showNotice(element, message, kind = 'info') {
        element.textContent = message;
        element.dataset.kind = kind;
        element.classList.remove('hidden');
    }

    function clearNotice(element) {
        element.textContent = '';
        element.classList.add('hidden');
    }

    function makeId() {
        return crypto.randomUUID
            ? crypto.randomUUID().replaceAll('-', '')
            : `${Date.now().toString(36)}${Math.random().toString(36).slice(2)}`;
    }

    function makeQuestion() {
        return {
            id: makeId(),
            prompt: '',
            options: [
                { id: makeId(), text: '' },
                { id: makeId(), text: '' },
            ],
            correct_option_id: '',
        };
    }

    if (page === 'host') startHost();
    if (page === 'student') startStudent();

    async function startHost() {
        const loginPanel = byId('login-panel');
        const hostApp = byId('host-app');
        const loginForm = byId('login-form');
        const notice = byId('notice');
        const loginNotice = byId('login-notice');
        const editor = byId('question-list');
        const editorTitle = byId('quiz-title');
        let editorQuestions = [];
        let started = false;
        let phase = 'draft';

        const showLogin = () => {
            hostApp.classList.add('hidden');
            byId('logout-button').classList.add('hidden');
            loginPanel.classList.remove('hidden');
        };

        const showHost = () => {
            loginPanel.classList.add('hidden');
            hostApp.classList.remove('hidden');
            byId('logout-button').classList.remove('hidden');
        };

        const loadSnapshot = async () => {
            try {
                const snapshot = await request('host_state');
                showHost();
                renderHostDashboard(snapshot);
                if (!started) {
                    editorTitle.value = snapshot.title;
                    editorQuestions = snapshot.questions.map((question) => structuredClone(question));
                    renderEditor();
                    started = true;
                }
                phase = snapshot.phase;
                setEditorLocked(phase !== 'draft');
            } catch (error) {
                if (error.status === 401) {
                    showLogin();
                    showNotice(loginNotice, error.message, 'error');
                    return;
                }
                showNotice(started ? notice : loginNotice, error.message, 'error');
            }
        };

        function setEditorLocked(locked) {
            editorTitle.disabled = locked;
            byId('add-question').disabled = locked;
            byId('save-quiz').disabled = locked;
            editor.querySelectorAll('input, textarea, button').forEach((control) => {
                control.disabled = locked;
            });
        }

        function renderEditor() {
            editor.replaceChildren();
            byId('question-count').textContent = `${editorQuestions.length} question${editorQuestions.length === 1 ? '' : 's'}`;

            editorQuestions.forEach((question, questionIndex) => {
                const card = document.createElement('article');
                card.className = 'question-card';

                const cardHead = document.createElement('div');
                cardHead.className = 'question-card-head';
                const heading = document.createElement('strong');
                heading.textContent = `Question ${questionIndex + 1}`;
                const removeQuestion = document.createElement('button');
                removeQuestion.type = 'button';
                removeQuestion.className = 'text-button';
                removeQuestion.textContent = 'Remove';
                removeQuestion.addEventListener('click', () => {
                    editorQuestions.splice(questionIndex, 1);
                    renderEditor();
                });
                cardHead.append(heading, removeQuestion);

                const prompt = document.createElement('textarea');
                prompt.className = 'question-prompt';
                prompt.maxLength = 500;
                prompt.placeholder = 'Write your question…';
                prompt.value = question.prompt;
                prompt.setAttribute('aria-label', `Question ${questionIndex + 1} text`);
                prompt.addEventListener('input', () => { question.prompt = prompt.value; });
                card.append(cardHead, prompt);

                question.options.forEach((option, optionIndex) => {
                    const row = document.createElement('div');
                    row.className = 'option-row';
                    const radio = document.createElement('input');
                    radio.type = 'radio';
                    radio.name = `correct-${question.id}`;
                    radio.checked = question.correct_option_id === option.id;
                    radio.setAttribute('aria-label', `Mark option ${optionIndex + 1} correct`);
                    radio.addEventListener('change', () => { question.correct_option_id = option.id; });

                    const text = document.createElement('input');
                    text.type = 'text';
                    text.maxLength = 200;
                    text.placeholder = `Option ${optionIndex + 1}`;
                    text.value = option.text;
                    text.setAttribute('aria-label', `Question ${questionIndex + 1}, option ${optionIndex + 1}`);
                    text.addEventListener('input', () => { option.text = text.value; });

                    const removeOption = document.createElement('button');
                    removeOption.type = 'button';
                    removeOption.className = 'option-remove';
                    removeOption.textContent = '×';
                    removeOption.title = 'Remove this option';
                    removeOption.disabled = question.options.length <= 2;
                    removeOption.addEventListener('click', () => {
                        question.options = question.options.filter((item) => item.id !== option.id);
                        if (question.correct_option_id === option.id) question.correct_option_id = '';
                        renderEditor();
                    });
                    row.append(radio, text, removeOption);
                    card.append(row);
                });

                const addOption = document.createElement('button');
                addOption.type = 'button';
                addOption.className = 'text-button';
                addOption.textContent = '＋ Add option';
                addOption.disabled = question.options.length >= 6;
                addOption.addEventListener('click', () => {
                    question.options.push({ id: makeId(), text: '' });
                    renderEditor();
                });
                const optionHelp = document.createElement('p');
                optionHelp.className = 'option-help';
                optionHelp.textContent = 'Select the circle beside the right answer.';
                card.append(addOption, optionHelp);
                editor.append(card);
            });
            setEditorLocked(phase !== 'draft');
        }

        function renderHostDashboard(snapshot) {
            phase = snapshot.phase;
            const phaseLabel = { draft: 'Waiting room', running: 'Quiz live', finished: 'Quiz complete' }[phase];
            const badge = byId('phase-badge');
            badge.textContent = phaseLabel;
            badge.dataset.phase = phase;

            const stats = [
                ['Students', snapshot.summary.students],
                ['Questions', snapshot.summary.questions],
                ['Correct answers', snapshot.summary.correct],
                ['Class accuracy', `${snapshot.summary.accuracy}%`],
            ];
            const summary = byId('summary-grid');
            summary.replaceChildren();
            stats.forEach(([label, value]) => {
                const card = document.createElement('div');
                card.className = 'stat-card';
                const number = document.createElement('span');
                number.className = 'stat-value';
                number.textContent = value;
                const caption = document.createElement('span');
                caption.className = 'stat-label';
                caption.textContent = label;
                card.append(number, caption);
                summary.append(card);
            });

            const controlTitle = byId('control-title');
            const description = byId('control-description');
            const launch = byId('launch-button');
            const previous = byId('previous-button');
            const advance = byId('advance-button');
            const reset = byId('reset-button');
            launch.classList.toggle('hidden', phase !== 'draft');
            previous.classList.toggle('hidden', phase !== 'running');
            advance.classList.toggle('hidden', phase !== 'running');
            reset.classList.toggle('hidden', phase === 'draft');
            launch.disabled = snapshot.questions.length === 0;
            previous.disabled = snapshot.currentQuestion === 0;

            if (phase === 'draft') {
                controlTitle.textContent = 'Ready when you are';
                description.textContent = 'Students can register while you prepare. Save your questions, then launch the quiz.';
            } else if (phase === 'running') {
                controlTitle.textContent = `Question ${snapshot.currentQuestion + 1} of ${snapshot.questions.length}`;
                description.textContent = 'Students answer on their own devices. Move the class forward when you’re ready.';
                advance.textContent = snapshot.currentQuestion + 1 >= snapshot.questions.length ? 'Finish quiz →' : 'Next question →';
            } else {
                controlTitle.textContent = 'Quiz complete';
                description.textContent = 'Review the class answers below, or reset the room to play again.';
            }

            byId('student-count').textContent = snapshot.summary.students;
            renderParticipants(snapshot.participants);
            renderQuestionStats(snapshot.questionStats);
        }

        function renderParticipants(participants) {
            const list = byId('participants-list');
            list.replaceChildren();
            if (participants.length === 0) {
                const empty = document.createElement('p');
                empty.className = 'empty-state';
                empty.textContent = 'No students yet. Share the student room link to invite your class.';
                list.append(empty);
                return;
            }

            participants.forEach((participant) => {
                const details = document.createElement('details');
                details.className = 'participant';
                const summary = document.createElement('summary');
                summary.className = 'participant-summary';
                const nickname = document.createElement('span');
                nickname.textContent = participant.nickname;
                const score = document.createElement('span');
                score.className = 'participant-score';
                score.textContent = `${participant.correct} correct · ${participant.incorrect} incorrect`;
                summary.append(nickname, score);
                details.append(summary);

                const answers = document.createElement('div');
                answers.className = 'participant-details';
                if (participant.answers.length === 0) {
                    const waiting = document.createElement('p');
                    waiting.textContent = 'No questions have been added yet.';
                    answers.append(waiting);
                }
                participant.answers.forEach((answer, index) => {
                    const line = document.createElement('p');
                    const result = document.createElement('span');
                    result.className = `status-${answer.status}`;
                    result.textContent = answer.status === 'unanswered'
                        ? 'Not answered'
                        : answer.status[0].toUpperCase() + answer.status.slice(1);
                    line.append(document.createTextNode(`${index + 1}. ${answer.question} — `), result);
                    if (answer.chosen !== null) line.append(document.createTextNode(` · Chose: ${answer.chosen}`));
                    if (answer.status !== 'correct') line.append(document.createTextNode(` · Correct: ${answer.correct}`));
                    answers.append(line);
                });
                details.append(answers);
                list.append(details);
            });
        }

        function renderQuestionStats(questionStats) {
            const wrap = byId('results-table-wrap');
            wrap.replaceChildren();
            if (questionStats.length === 0) {
                const empty = document.createElement('p');
                empty.className = 'empty-state';
                empty.textContent = 'Question statistics will appear here after you add questions.';
                wrap.append(empty);
                return;
            }

            const table = document.createElement('table');
            table.className = 'results-table';
            const head = document.createElement('thead');
            const headingRow = document.createElement('tr');
            ['Question', 'Correct', 'Incorrect', 'Not answered'].forEach((label) => {
                const cell = document.createElement('th');
                cell.textContent = label;
                headingRow.append(cell);
            });
            head.append(headingRow);
            const body = document.createElement('tbody');
            questionStats.forEach((item, index) => {
                const row = document.createElement('tr');
                [ `${index + 1}. ${item.prompt}`, item.correct, item.incorrect, item.unanswered ].forEach((value) => {
                    const cell = document.createElement('td');
                    cell.textContent = value;
                    row.append(cell);
                });
                body.append(row);
            });
            table.append(head, body);
            wrap.append(table);
        }

        async function saveQuestions() {
            const questions = editorQuestions.map((question) => ({
                ...question,
                prompt: question.prompt.trim(),
                options: question.options.map((option) => ({ ...option, text: option.text.trim() })),
            }));
            await request('save_quiz', {
                method: 'POST',
                body: { title: editorTitle.value.trim(), questions },
            });
            editorQuestions = questions;
            await loadSnapshot();
            showNotice(notice, 'Your quiz has been saved on this computer.', 'success');
        }

        loginForm.addEventListener('submit', async (event) => {
            event.preventDefault();
            clearNotice(notice);
            clearNotice(loginNotice);
            try {
                await request('host_login', {
                    method: 'POST',
                    body: { password: new FormData(loginForm).get('password') },
                });
                loginForm.reset();
                started = false;
                await loadSnapshot();
                window.setInterval(loadSnapshot, 1800);
            } catch (error) {
                showNotice(loginNotice, error.message, 'error');
            }
        });

        byId('add-question').addEventListener('click', () => {
            editorQuestions.push(makeQuestion());
            renderEditor();
        });
        byId('save-quiz').addEventListener('click', async () => {
            try {
                clearNotice(notice);
                await saveQuestions();
                showNotice(notice, 'Your quiz has been saved on this computer.', 'success');
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });
        byId('launch-button').addEventListener('click', async () => {
            try {
                clearNotice(notice);
                await saveQuestions();
                await request('launch', { method: 'POST', body: {} });
                await loadSnapshot();
                showNotice(notice, 'The quiz is live. Students can answer the first question now.', 'success');
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });
        byId('advance-button').addEventListener('click', async () => {
            try {
                await request('advance', { method: 'POST', body: {} });
                await loadSnapshot();
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });
        byId('previous-button').addEventListener('click', async () => {
            try {
                await request('previous', { method: 'POST', body: {} });
                await loadSnapshot();
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });
        byId('reset-button').addEventListener('click', async () => {
            if (!window.confirm('Reset this quiz for a new class? This removes the registered students and their results, but keeps your saved questions.')) return;
            try {
                await request('reset', { method: 'POST', body: {} });
                editorQuestions = [];
                started = false;
                await loadSnapshot();
                showNotice(notice, 'The room is reset. Your questions are still saved.', 'success');
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });
        byId('logout-button').addEventListener('click', async () => {
            try {
                await request('host_logout', { method: 'POST', body: {} });
                showLogin();
            } catch (error) {
                showNotice(notice, error.message, 'error');
            }
        });

        try {
            const auth = await request('auth_status');
            if (auth.authenticated) {
                await loadSnapshot();
                window.setInterval(loadSnapshot, 1800);
            } else {
                showLogin();
            }
        } catch (error) {
            showLogin();
            showNotice(loginNotice, error.message, 'error');
        }
    }

    async function startStudent() {
        const joinPanel = byId('join-panel');
        const room = byId('student-room');
        const form = byId('join-form');
        const notice = byId('student-notice');
        const joinNotice = byId('join-notice');
        const content = byId('student-content');
        let token = localStorage.getItem(studentTokenKey);
        let timer = null;
        let submitting = false;

        function showJoin(message = '') {
            joinPanel.classList.remove('hidden');
            room.classList.add('hidden');
            if (message) showNotice(joinNotice, message, 'error');
            if (timer !== null) window.clearInterval(timer);
            timer = null;
        }

        function showRoom() {
            joinPanel.classList.add('hidden');
            room.classList.remove('hidden');
        }

        function renderStudent(snapshot) {
            showRoom();
            byId('student-title').textContent = snapshot.title;
            byId('student-name').textContent = snapshot.nickname;
            const phaseBadge = byId('student-phase');
            phaseBadge.textContent = snapshot.phase === 'running'
                ? `Question ${snapshot.questionNumber} / ${snapshot.questionCount}`
                : snapshot.phase === 'finished' ? 'Complete' : 'Waiting';
            phaseBadge.dataset.phase = snapshot.phase;
            content.replaceChildren();

            if (snapshot.phase === 'draft') {
                const waiting = document.createElement('div');
                waiting.className = 'waiting-state';
                const icon = document.createElement('div');
                icon.className = 'waiting-icon';
                icon.textContent = '✦';
                const heading = document.createElement('h2');
                heading.textContent = 'You’re registered!';
                const message = document.createElement('p');
                message.className = 'muted';
                message.textContent = 'Stay on this page. Your teacher will start the quiz when everyone is ready.';
                waiting.append(icon, heading, message);
                content.append(waiting);
                return;
            }

            if (snapshot.phase === 'running' && snapshot.currentQuestion) {
                const number = document.createElement('p');
                number.className = 'question-number';
                number.textContent = `Question ${snapshot.questionNumber} of ${snapshot.questionCount}`;
                const prompt = document.createElement('h2');
                prompt.className = 'student-question';
                prompt.textContent = snapshot.currentQuestion.prompt;
                const options = document.createElement('div');
                options.className = 'answer-list';
                snapshot.currentQuestion.options.forEach((option) => {
                    const button = document.createElement('button');
                    button.type = 'button';
                    button.className = 'answer-option';
                    button.textContent = option.text;
                    button.disabled = snapshot.alreadyAnswered || submitting;
                    if (snapshot.myAnswer === option.id) button.classList.add('selected');
                    button.addEventListener('click', async () => {
                        if (submitting) return;
                        submitting = true;
                        try {
                            await request('answer', {
                                method: 'POST',
                                body: {
                                    token,
                                    question_id: snapshot.currentQuestion.id,
                                    option_id: option.id,
                                },
                            });
                            await pollStudent();
                        } catch (error) {
                            showNotice(notice, error.message, 'error');
                        } finally {
                            submitting = false;
                        }
                    });
                    options.append(button);
                });
                const help = document.createElement('p');
                help.className = 'answer-help';
                help.textContent = snapshot.alreadyAnswered
                    ? 'Answer submitted. You’ll see the next question when your teacher moves on.'
                    : 'Choose one answer. Your teacher will show the next question when the class is ready.';
                content.append(number, prompt, options, help);
                return;
            }

            if (snapshot.phase === 'finished') {
                const finished = document.createElement('div');
                finished.className = 'finished-state';
                const heading = document.createElement('h2');
                heading.textContent = 'Quiz complete!';
                const intro = document.createElement('p');
                intro.className = 'muted';
                intro.textContent = `Nice work, ${snapshot.nickname}. Here are your results.`;
                const chips = document.createElement('div');
                chips.className = 'finish-score';
                [
                    [`${snapshot.score.correct} correct`, 'status-correct'],
                    [`${snapshot.score.incorrect} incorrect`, 'status-incorrect'],
                    [`${snapshot.score.unanswered} unanswered`, ''],
                ].forEach(([label, className]) => {
                    const chip = document.createElement('span');
                    chip.className = `score-chip ${className}`;
                    chip.textContent = label;
                    chips.append(chip);
                });
                const review = document.createElement('div');
                review.className = 'finish-review';
                snapshot.finishedAnswers.forEach((answer, index) => {
                    const item = document.createElement('article');
                    item.className = 'review-item';
                    const question = document.createElement('strong');
                    question.textContent = `${index + 1}. ${answer.question}`;
                    const status = document.createElement('p');
                    status.className = `status-${answer.status}`;
                    status.textContent = answer.status === 'unanswered'
                        ? 'Not answered'
                        : `${answer.status[0].toUpperCase()}${answer.status.slice(1)} — your answer: ${answer.chosen}`;
                    item.append(question, status);
                    if (answer.status !== 'correct') {
                        const rightAnswer = document.createElement('p');
                        rightAnswer.textContent = `Correct answer: ${answer.correct}`;
                        item.append(rightAnswer);
                    }
                    review.append(item);
                });
                finished.append(heading, intro, chips, review);
                content.append(finished);
            }
        }

        async function pollStudent() {
            try {
                const snapshot = await request('student_state', {
                    method: 'POST',
                    body: { token },
                });
                clearNotice(notice);
                renderStudent(snapshot);
            } catch (error) {
                if (error.status === 404) {
                    localStorage.removeItem(studentTokenKey);
                    token = null;
                    showJoin(error.message);
                } else {
                    showNotice(notice, error.message, 'error');
                }
            }
        }

        form.addEventListener('submit', async (event) => {
            event.preventDefault();
            const nickname = new FormData(form).get('nickname');
            try {
                const registration = await request('register', {
                    method: 'POST',
                    body: { nickname },
                });
                token = registration.token;
                localStorage.setItem(studentTokenKey, token);
                clearNotice(joinNotice);
                clearNotice(notice);
                await pollStudent();
                if (timer === null) timer = window.setInterval(pollStudent, 1800);
            } catch (error) {
                showNotice(joinNotice, error.message, 'error');
            }
        });

        if (token) {
            joinPanel.classList.add('hidden');
            room.classList.remove('hidden');
            await pollStudent();
            if (token) timer = window.setInterval(pollStudent, 1800);
        }
    }
})();
