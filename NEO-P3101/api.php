<?php
declare(strict_types=1);

require_once __DIR__ . '/lib.php';

session_set_cookie_params([
    'httponly' => true,
    'samesite' => 'Strict',
    'secure' => !empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] !== 'off',
]);
session_start();

header('Cache-Control: no-store, private');

function classquiz_read_body(): array
{
    $body = file_get_contents('php://input');
    if ($body === false || $body === '') {
        return [];
    }
    $decoded = json_decode($body, true);
    if (!is_array($decoded)) {
        classquiz_json_response(['error' => 'The request body must be valid JSON.'], 400);
    }

    return $decoded;
}

function classquiz_require_method(string $method): void
{
    if ($_SERVER['REQUEST_METHOD'] !== $method) {
        header('Allow: ' . $method);
        classquiz_json_response(['error' => 'This request method is not allowed.'], 405);
    }
}

try {
    $action = (string)($_GET['action'] ?? '');

    if ($_SERVER['REQUEST_METHOD'] === 'GET') {
        if ($action === 'auth_status') {
            classquiz_json_response(['authenticated' => !empty($_SESSION['classquiz_host_authenticated'])]);
        }

        if ($action === 'host_state') {
            classquiz_require_host();
            classquiz_json_response(classquiz_with_state(
                static fn(array &$state): array => classquiz_host_snapshot($state)
            ));
        }

        classquiz_json_response(['error' => 'Unknown API action.'], 404);
    }

    classquiz_require_method('POST');
    $body = classquiz_read_body();

    if ($action === 'host_login') {
        $password = (string)($body['password'] ?? '');
        if (!hash_equals(classquiz_host_password(), $password)) {
            classquiz_json_response(['error' => 'That host password is not correct.'], 401);
        }
        session_regenerate_id(true);
        $_SESSION['classquiz_host_authenticated'] = true;
        classquiz_json_response(['ok' => true]);
    }

    if ($action === 'host_logout') {
        classquiz_require_host();
        $_SESSION = [];
        session_destroy();
        classquiz_json_response(['ok' => true]);
    }

    if ($action === 'student_state') {
        $token = (string)($body['token'] ?? '');
        $snapshot = classquiz_with_state(static function (array &$state) use ($token): ?array {
            $participant = classquiz_find_participant($state, $token);

            return $participant === null ? null : classquiz_student_snapshot($state, $participant);
        });
        if ($snapshot === null) {
            classquiz_json_response(['error' => 'This student registration is no longer available. Please register again.'], 404);
        }
        classquiz_json_response($snapshot);
    }

    if ($action === 'register') {
        $nickname = trim((string)($body['nickname'] ?? ''));
        if ($nickname === '' || classquiz_text_length($nickname) > 32) {
            classquiz_json_response(['error' => 'Choose a nickname between 1 and 32 characters long.'], 422);
        }
        $registered = classquiz_with_state(static function (array &$state) use ($nickname): array {
            if (!in_array($state['phase'], ['draft', 'running'], true)) {
                classquiz_json_response(['error' => 'This quiz has finished. Ask the host to reset it before joining.'], 409);
            }
            foreach ($state['participants'] as $participant) {
                if (classquiz_lowercase($participant['nickname']) === classquiz_lowercase($nickname)) {
                    classquiz_json_response(['error' => 'That nickname is already in use. Try adding an initial or number.'], 409);
                }
            }

            $id = bin2hex(random_bytes(12));
            $token = bin2hex(random_bytes(32));
            $state['participants'][] = [
                'id' => $id,
                'nickname' => $nickname,
                'token_hash' => hash('sha256', $token),
                'joined_at' => gmdate('c'),
            ];

            return ['token' => $token, 'nickname' => $nickname];
        });
        classquiz_json_response($registered, 201);
    }

    if ($action === 'answer') {
        $token = (string)($body['token'] ?? '');
        $questionId = classquiz_clean_id($body['question_id'] ?? null);
        $optionId = classquiz_clean_id($body['option_id'] ?? null);
        if ($questionId === null || $optionId === null) {
            classquiz_json_response(['error' => 'Choose one of the available answer options.'], 422);
        }
        classquiz_with_state(static function (array &$state) use ($token, $questionId, $optionId): void {
            $participant = classquiz_find_participant($state, $token);
            if ($participant === null) {
                classquiz_json_response(['error' => 'Your registration could not be found. Please register again.'], 404);
            }
            if ($state['phase'] !== 'running' || !isset($state['questions'][$state['current_question']])) {
                classquiz_json_response(['error' => 'The host has not opened a question yet.'], 409);
            }
            $question = $state['questions'][$state['current_question']];
            if ($question['id'] !== $questionId
                || !in_array($optionId, array_column($question['options'], 'id'), true)) {
                classquiz_json_response(['error' => 'That question or answer is no longer active.'], 409);
            }
            if (isset($state['answers'][$participant['id']][$questionId])) {
                classquiz_json_response(['error' => 'You have already answered this question.'], 409);
            }
            $state['answers'][$participant['id']][$questionId] = $optionId;
        });
        classquiz_json_response(['ok' => true]);
    }

    classquiz_require_host();

    if ($action === 'save_quiz') {
        $title = trim((string)($body['title'] ?? ''));
        if ($title === '' || classquiz_text_length($title) > 80) {
            classquiz_json_response(['error' => 'The quiz title must be between 1 and 80 characters.'], 422);
        }
        $questions = classquiz_validate_questions($body['questions'] ?? null);
        classquiz_with_state(static function (array &$state) use ($title, $questions): void {
            if ($state['phase'] !== 'draft') {
                classquiz_json_response(['error' => 'Questions can only be edited while the quiz is waiting to launch.'], 409);
            }
            $state['title'] = $title;
            $state['questions'] = $questions;
        });
        classquiz_json_response(['ok' => true]);
    }

    if ($action === 'launch') {
        classquiz_with_state(static function (array &$state): void {
            if ($state['phase'] !== 'draft') {
                classquiz_json_response(['error' => 'Reset the quiz before launching it again.'], 409);
            }
            if (count($state['questions']) === 0) {
                classquiz_json_response(['error' => 'Add and save at least one question before launching.'], 422);
            }
            $state['phase'] = 'running';
            $state['current_question'] = 0;
            $state['answers'] = [];
        });
        classquiz_json_response(['ok' => true]);
    }

    if ($action === 'advance' || $action === 'previous') {
        classquiz_with_state(static function (array &$state) use ($action): void {
            if ($state['phase'] !== 'running') {
                classquiz_json_response(['error' => 'There is no active quiz to navigate.'], 409);
            }
            if ($action === 'previous') {
                $state['current_question'] = max(0, $state['current_question'] - 1);
                return;
            }
            if ($state['current_question'] + 1 >= count($state['questions'])) {
                $state['phase'] = 'finished';
            } else {
                $state['current_question']++;
            }
        });
        classquiz_json_response(['ok' => true]);
    }

    if ($action === 'reset') {
        classquiz_with_state(static function (array &$state): void {
            $state['phase'] = 'draft';
            $state['current_question'] = 0;
            $state['participants'] = [];
            $state['answers'] = [];
        });
        classquiz_json_response(['ok' => true]);
    }

    classquiz_json_response(['error' => 'Unknown API action.'], 404);
} catch (Throwable $error) {
    error_log('ClassQuiz error: ' . $error->getMessage());
    classquiz_json_response(['error' => 'The app could not complete that request. Check the PHP server console for details.'], 500);
}
