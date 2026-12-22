<?php
declare(strict_types=1);

require_once __DIR__ . '/config.php';

const CLASSQUIZ_STORAGE_DIRECTORY = __DIR__ . '/storage';
const CLASSQUIZ_DATA_FILE = CLASSQUIZ_STORAGE_DIRECTORY . '/classquiz.php';
const CLASSQUIZ_LOCK_FILE = CLASSQUIZ_STORAGE_DIRECTORY . '/classquiz.lock';

function classquiz_default_state(): array
{
    return [
        'title' => 'Classroom Quiz',
        'phase' => 'draft',
        'current_question' => 0,
        'questions' => [],
        'participants' => [],
        'answers' => [],
    ];
}

function classquiz_prepare_storage(): void
{
    if (!is_dir(CLASSQUIZ_STORAGE_DIRECTORY)
        && !mkdir(CLASSQUIZ_STORAGE_DIRECTORY, 0775, true)
        && !is_dir(CLASSQUIZ_STORAGE_DIRECTORY)) {
        throw new RuntimeException('The storage folder could not be created.');
    }

    if (!file_exists(CLASSQUIZ_LOCK_FILE)
        && file_put_contents(CLASSQUIZ_LOCK_FILE, '') === false) {
        throw new RuntimeException('The storage lock file could not be created.');
    }
}

function classquiz_load_state(): array
{
    if (!file_exists(CLASSQUIZ_DATA_FILE)) {
        return classquiz_default_state();
    }

    // The data file contains only a PHP array written by var_export().
    // Its guard prevents the saved class data from being shown in a browser.
    if (!defined('CLASSQUIZ_STORAGE_ACCESS')) {
        define('CLASSQUIZ_STORAGE_ACCESS', true);
    }
    $state = require CLASSQUIZ_DATA_FILE;

    if (!is_array($state)
        || !isset($state['title'], $state['phase'], $state['questions'], $state['participants'], $state['answers'])
        || !is_array($state['questions'])
        || !is_array($state['participants'])
        || !is_array($state['answers'])) {
        throw new RuntimeException('The saved quiz file is damaged. Restore a backup or remove storage/classquiz.php to start fresh.');
    }

    return $state;
}

function classquiz_save_state(array $state): void
{
    $contents = "<?php\n"
        . "if (!defined('CLASSQUIZ_STORAGE_ACCESS')) { http_response_code(404); exit; }\n"
        . 'return ' . var_export($state, true) . ";\n";

    // Callers hold the lock file while writing, so browser requests cannot
    // read a half-written file or overwrite one another's changes.
    $handle = fopen(CLASSQUIZ_DATA_FILE, 'wb');
    if ($handle === false) {
        throw new RuntimeException('The quiz data file could not be opened for writing.');
    }

    try {
        if (fwrite($handle, $contents) !== strlen($contents) || !fflush($handle)) {
            throw new RuntimeException('The quiz data file could not be saved completely.');
        }
    } finally {
        fclose($handle);
    }
}

/**
 * Run a state operation while holding an exclusive lock.
 *
 * The class has a modest number of clients, so using one lock for reads and
 * writes keeps persistence straightforward and prevents lost updates.
 */
function classquiz_with_state(callable $operation): mixed
{
    classquiz_prepare_storage();
    $lock = fopen(CLASSQUIZ_LOCK_FILE, 'c+');
    if ($lock === false || !flock($lock, LOCK_EX)) {
        throw new RuntimeException('The quiz data is temporarily unavailable.');
    }

    try {
        $state = classquiz_load_state();
        $result = $operation($state);
        classquiz_save_state($state);

        return $result;
    } finally {
        flock($lock, LOCK_UN);
        fclose($lock);
    }
}

function classquiz_json_response(array $payload, int $status = 200): never
{
    http_response_code($status);
    header('Content-Type: application/json; charset=utf-8');
    header('Cache-Control: no-store, private');
    echo json_encode($payload, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    exit;
}

function classquiz_require_host(): void
{
    if (empty($_SESSION['classquiz_host_authenticated'])) {
        classquiz_json_response(['error' => 'Please sign in to the host page.'], 401);
    }
}

function classquiz_find_participant(array $state, string $token): ?array
{
    if ($token === '') {
        return null;
    }
    $tokenHash = hash('sha256', $token);

    foreach ($state['participants'] as $participant) {
        if (hash_equals($participant['token_hash'], $tokenHash)) {
            return $participant;
        }
    }

    return null;
}

function classquiz_student_snapshot(array $state, array $participant): array
{
    $snapshot = [
        'title' => $state['title'],
        'phase' => $state['phase'],
        'nickname' => $participant['nickname'],
        'currentQuestion' => null,
        'questionNumber' => 0,
        'questionCount' => count($state['questions']),
        'alreadyAnswered' => false,
        'myAnswer' => null,
        'score' => null,
        'finishedAnswers' => [],
    ];

    if ($state['phase'] === 'running' && isset($state['questions'][$state['current_question']])) {
        $question = $state['questions'][$state['current_question']];
        $answerId = $state['answers'][$participant['id']][$question['id']] ?? null;
        $snapshot['currentQuestion'] = [
            'id' => $question['id'],
            'prompt' => $question['prompt'],
            'options' => array_map(
                static fn(array $option): array => ['id' => $option['id'], 'text' => $option['text']],
                $question['options']
            ),
        ];
        $snapshot['questionNumber'] = $state['current_question'] + 1;
        $snapshot['alreadyAnswered'] = $answerId !== null;
        if ($answerId !== null) {
            $snapshot['myAnswer'] = $answerId;
        }
    }

    if ($state['phase'] === 'finished') {
        $correctCount = 0;
        $incorrectCount = 0;
        $unansweredCount = 0;
        foreach ($state['questions'] as $question) {
            $answerId = $state['answers'][$participant['id']][$question['id']] ?? null;
            $isCorrect = $answerId !== null && $answerId === $question['correct_option_id'];
            if ($isCorrect) {
                $correctCount++;
            } elseif ($answerId === null) {
                $unansweredCount++;
            } else {
                $incorrectCount++;
            }
            $snapshot['finishedAnswers'][] = [
                'question' => $question['prompt'],
                'chosen' => classquiz_option_text($question, $answerId),
                'correct' => classquiz_option_text($question, $question['correct_option_id']),
                'status' => $answerId === null ? 'unanswered' : ($isCorrect ? 'correct' : 'incorrect'),
            ];
        }
        $snapshot['score'] = [
            'correct' => $correctCount,
            'incorrect' => $incorrectCount,
            'unanswered' => $unansweredCount,
            'total' => count($snapshot['finishedAnswers']),
        ];
    }

    return $snapshot;
}

function classquiz_option_text(array $question, ?string $optionId): ?string
{
    if ($optionId === null) {
        return null;
    }
    foreach ($question['options'] as $option) {
        if ($option['id'] === $optionId) {
            return $option['text'];
        }
    }

    return null;
}

function classquiz_text_length(string $text): int
{
    $matched = preg_match_all('/./us', $text, $characters);

    return $matched === false ? strlen($text) : $matched;
}

function classquiz_lowercase(string $text): string
{
    return function_exists('mb_strtolower') ? mb_strtolower($text, 'UTF-8') : strtolower($text);
}

function classquiz_host_snapshot(array $state): array
{
    $participants = [];
    foreach ($state['participants'] as $participant) {
        $answers = [];
        $correctCount = 0;
        $incorrectCount = 0;
        $unansweredCount = 0;
        foreach ($state['questions'] as $question) {
            $answerId = $state['answers'][$participant['id']][$question['id']] ?? null;
            $isCorrect = $answerId !== null && $answerId === $question['correct_option_id'];
            $status = $answerId === null ? 'unanswered' : ($isCorrect ? 'correct' : 'incorrect');
            $correctCount += $status === 'correct' ? 1 : 0;
            $incorrectCount += $status === 'incorrect' ? 1 : 0;
            $unansweredCount += $status === 'unanswered' ? 1 : 0;
            $answers[] = [
                'question' => $question['prompt'],
                'chosen' => classquiz_option_text($question, $answerId),
                'correct' => classquiz_option_text($question, $question['correct_option_id']),
                'status' => $status,
            ];
        }
        $participants[] = [
            'nickname' => $participant['nickname'],
            'joinedAt' => $participant['joined_at'],
            'answers' => $answers,
            'correct' => $correctCount,
            'incorrect' => $incorrectCount,
            'unanswered' => $unansweredCount,
        ];
    }

    $questionStats = [];
    foreach ($state['questions'] as $question) {
        $counts = ['correct' => 0, 'incorrect' => 0, 'unanswered' => 0];
        foreach ($state['participants'] as $participant) {
            $answerId = $state['answers'][$participant['id']][$question['id']] ?? null;
            $status = $answerId === null
                ? 'unanswered'
                : ($answerId === $question['correct_option_id'] ? 'correct' : 'incorrect');
            $counts[$status]++;
        }
        $questionStats[] = [
            'prompt' => $question['prompt'],
            'correct' => $counts['correct'],
            'incorrect' => $counts['incorrect'],
            'unanswered' => $counts['unanswered'],
        ];
    }

    $correctAnswers = array_sum(array_column($participants, 'correct'));
    $incorrectAnswers = array_sum(array_column($participants, 'incorrect'));
    $unansweredAnswers = array_sum(array_column($participants, 'unanswered'));
    $answeredAnswers = $correctAnswers + $incorrectAnswers;

    return [
        'title' => $state['title'],
        'phase' => $state['phase'],
        'currentQuestion' => $state['current_question'],
        'questions' => $state['questions'],
        'participants' => $participants,
        'questionStats' => $questionStats,
        'summary' => [
            'students' => count($participants),
            'questions' => count($state['questions']),
            'correct' => $correctAnswers,
            'incorrect' => $incorrectAnswers,
            'unanswered' => $unansweredAnswers,
            'accuracy' => $answeredAnswers > 0 ? round(($correctAnswers / $answeredAnswers) * 100) : 0,
        ],
    ];
}

function classquiz_validate_questions(mixed $input): array
{
    if (!is_array($input) || count($input) > 100) {
        classquiz_json_response(['error' => 'A quiz can contain up to 100 questions.'], 422);
    }

    $questions = [];
    foreach ($input as $question) {
        if (!is_array($question)) {
            classquiz_json_response(['error' => 'One of the questions is not valid.'], 422);
        }
        $id = classquiz_clean_id($question['id'] ?? null);
        $prompt = trim((string)($question['prompt'] ?? ''));
        $optionsInput = $question['options'] ?? null;
        $correctId = classquiz_clean_id($question['correct_option_id'] ?? null);

        if ($id === null || $prompt === '' || classquiz_text_length($prompt) > 500 || !is_array($optionsInput)
            || count($optionsInput) < 2 || count($optionsInput) > 6) {
            classquiz_json_response(['error' => 'Each question needs text (up to 500 characters) and between 2 and 6 options.'], 422);
        }

        $options = [];
        foreach ($optionsInput as $option) {
            if (!is_array($option)) {
                classquiz_json_response(['error' => 'One of the answer options is not valid.'], 422);
            }
            $optionId = classquiz_clean_id($option['id'] ?? null);
            $text = trim((string)($option['text'] ?? ''));
            if ($optionId === null || $text === '' || classquiz_text_length($text) > 200) {
                classquiz_json_response(['error' => 'Each option needs text (up to 200 characters).'], 422);
            }
            $options[] = ['id' => $optionId, 'text' => $text];
        }

        if (!in_array($correctId, array_column($options, 'id'), true)) {
            classquiz_json_response(['error' => 'Choose one of the question’s options as the correct answer.'], 422);
        }
        $questions[] = [
            'id' => $id,
            'prompt' => $prompt,
            'options' => $options,
            'correct_option_id' => $correctId,
        ];
    }

    return $questions;
}

function classquiz_clean_id(mixed $value): ?string
{
    if (!is_string($value) || !preg_match('/^[a-zA-Z0-9_-]{1,80}$/', $value)) {
        return null;
    }

    return $value;
}
