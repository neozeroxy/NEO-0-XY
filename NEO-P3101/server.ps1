# ClassQuiz's self-contained Windows server.
# Windows 10 includes Windows PowerShell, so students' devices and the host
# computer do not need PHP, a database, an installer, or an internet connection.

$ErrorActionPreference = 'Stop'
$script:ProjectFolder = Split-Path -Parent $MyInvocation.MyCommand.Path
$script:StorageFolder = Join-Path $script:ProjectFolder 'storage'
$script:DataFile = Join-Path $script:StorageFolder 'classquiz.json'
$script:PasswordFile = Join-Path $script:ProjectFolder 'host-password.txt'
$script:HostSessions = @{}
$script:Utf8 = New-Object System.Text.UTF8Encoding($false)

function ConvertTo-PlainValue($Value) {
    # ConvertFrom-Json creates PowerShell objects. Plain hashtables make it
    # easier to update the quiz and save it again as a regular JSON file.
    if ($null -eq $Value) {
        return $null
    }
    if ($Value -is [System.Collections.IDictionary]) {
        $copy = @{}
        foreach ($key in $Value.Keys) {
            $copy[$key] = ConvertTo-PlainValue $Value[$key]
        }
        return $copy
    }
    if ($Value -is [System.Management.Automation.PSCustomObject]) {
        $copy = @{}
        foreach ($property in $Value.PSObject.Properties) {
            $copy[$property.Name] = ConvertTo-PlainValue $property.Value
        }
        return $copy
    }
    if ($Value -is [System.Array]) {
        $copy = @()
        foreach ($item in $Value) {
            $copy += ,(ConvertTo-PlainValue $item)
        }
        return ,$copy
    }
    return $Value
}

function New-EmptyState {
    return @{
        title = 'Classroom Quiz'
        phase = 'draft'
        current_question = 0
        questions = @()
        participants = @()
        answers = @{}
    }
}

function Get-State {
    if (-not (Test-Path -LiteralPath $script:StorageFolder)) {
        New-Item -ItemType Directory -Path $script:StorageFolder -Force | Out-Null
    }
    if (-not (Test-Path -LiteralPath $script:DataFile)) {
        return (New-EmptyState)
    }
    $saved = Get-Content -LiteralPath $script:DataFile -Raw -Encoding UTF8 | ConvertFrom-Json
    $state = ConvertTo-PlainValue $saved
    foreach ($required in @('title', 'phase', 'current_question', 'questions', 'participants', 'answers')) {
        if (-not $state.ContainsKey($required)) {
            throw "The saved quiz file is missing '$required'. Keep a backup before changing storage files."
        }
    }
    return $state
}

function Save-State($State) {
    if (-not (Test-Path -LiteralPath $script:StorageFolder)) {
        New-Item -ItemType Directory -Path $script:StorageFolder -Force | Out-Null
    }
    # Write a complete temporary file first so an interrupted save does not
    # leave a half-written quiz or class results file behind.
    $temporaryFile = $script:DataFile + '.tmp'
    $json = ConvertTo-Json -InputObject $State -Depth 100
    [System.IO.File]::WriteAllText($temporaryFile, $json, $script:Utf8)
    Move-Item -LiteralPath $temporaryFile -Destination $script:DataFile -Force
}

function Get-TextLength([string]$Text) {
    return [System.Globalization.StringInfo]::ParseCombiningCharacters($Text).Length
}

function New-RandomHex([int]$ByteCount) {
    $bytes = New-Object byte[] $ByteCount
    $generator = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $generator.GetBytes($bytes)
    } finally {
        $generator.Dispose()
    }
    return ([System.BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant()
}

function Get-Sha256([string]$Text) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($Text))
        return ([System.BitConverter]::ToString($bytes)).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Test-SameText([string]$Left, [string]$Right) {
    return [string]::Equals($Left, $Right, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-OptionText($Question, $OptionId) {
    if ([string]::IsNullOrEmpty([string]$OptionId)) {
        return $null
    }
    foreach ($option in $Question.options) {
        if ($option.id -ceq $OptionId) {
            return [string]$option.text
        }
    }
    return $null
}

function Find-Participant($State, [string]$Token) {
    if ([string]::IsNullOrEmpty($Token)) {
        return $null
    }
    $tokenHash = Get-Sha256 $Token
    foreach ($participant in $State.participants) {
        if (Test-SameText ([string]$participant.token_hash) $tokenHash) {
            return $participant
        }
    }
    return $null
}

function Get-StudentSnapshot($State, $Participant) {
    $snapshot = @{
        title = $State.title
        phase = $State.phase
        nickname = $Participant.nickname
        currentQuestion = $null
        questionNumber = 0
        questionCount = $State.questions.Count
        alreadyAnswered = $false
        myAnswer = $null
        score = $null
        finishedAnswers = @()
    }

    if ($State.phase -eq 'running' -and $State.current_question -lt $State.questions.Count) {
        $question = $State.questions[$State.current_question]
        $answerId = $null
        if ($State.answers.ContainsKey($Participant.id) -and $State.answers[$Participant.id].ContainsKey($question.id)) {
            $answerId = $State.answers[$Participant.id][$question.id]
        }
        $options = @()
        foreach ($option in $question.options) {
            $options += @{
                id = $option.id
                text = $option.text
            }
        }
        $snapshot.currentQuestion = @{
            id = $question.id
            prompt = $question.prompt
            options = $options
        }
        $snapshot.questionNumber = $State.current_question + 1
        $snapshot.alreadyAnswered = $null -ne $answerId
        $snapshot.myAnswer = $answerId
    }

    if ($State.phase -eq 'finished') {
        $correctCount = 0
        $incorrectCount = 0
        $unansweredCount = 0
        foreach ($question in $State.questions) {
            $answerId = $null
            if ($State.answers.ContainsKey($Participant.id) -and $State.answers[$Participant.id].ContainsKey($question.id)) {
                $answerId = $State.answers[$Participant.id][$question.id]
            }
            if ($null -eq $answerId) {
                $status = 'unanswered'
                $unansweredCount++
            } elseif ($answerId -ceq $question.correct_option_id) {
                $status = 'correct'
                $correctCount++
            } else {
                $status = 'incorrect'
                $incorrectCount++
            }
            $snapshot.finishedAnswers += @{
                question = $question.prompt
                chosen = (Get-OptionText $question $answerId)
                correct = (Get-OptionText $question $question.correct_option_id)
                status = $status
            }
        }
        $snapshot.score = @{
            correct = $correctCount
            incorrect = $incorrectCount
            unanswered = $unansweredCount
            total = $State.questions.Count
        }
    }
    return $snapshot
}

function Get-HostSnapshot($State) {
    $participants = @()
    $questionStats = @()
    $totalCorrect = 0
    $totalIncorrect = 0
    $totalUnanswered = 0

    foreach ($participant in $State.participants) {
        $answers = @()
        $correctCount = 0
        $incorrectCount = 0
        $unansweredCount = 0
        foreach ($question in $State.questions) {
            $answerId = $null
            if ($State.answers.ContainsKey($participant.id) -and $State.answers[$participant.id].ContainsKey($question.id)) {
                $answerId = $State.answers[$participant.id][$question.id]
            }
            if ($null -eq $answerId) {
                $status = 'unanswered'
                $unansweredCount++
            } elseif ($answerId -ceq $question.correct_option_id) {
                $status = 'correct'
                $correctCount++
            } else {
                $status = 'incorrect'
                $incorrectCount++
            }
            $answers += @{
                question = $question.prompt
                chosen = (Get-OptionText $question $answerId)
                correct = (Get-OptionText $question $question.correct_option_id)
                status = $status
            }
        }
        $totalCorrect += $correctCount
        $totalIncorrect += $incorrectCount
        $totalUnanswered += $unansweredCount
        $participants += @{
            nickname = $participant.nickname
            joinedAt = $participant.joined_at
            answers = $answers
            correct = $correctCount
            incorrect = $incorrectCount
            unanswered = $unansweredCount
        }
    }

    foreach ($question in $State.questions) {
        $correctCount = 0
        $incorrectCount = 0
        $unansweredCount = 0
        foreach ($participant in $State.participants) {
            $answerId = $null
            if ($State.answers.ContainsKey($participant.id) -and $State.answers[$participant.id].ContainsKey($question.id)) {
                $answerId = $State.answers[$participant.id][$question.id]
            }
            if ($null -eq $answerId) {
                $unansweredCount++
            } elseif ($answerId -ceq $question.correct_option_id) {
                $correctCount++
            } else {
                $incorrectCount++
            }
        }
        $questionStats += @{
            prompt = $question.prompt
            correct = $correctCount
            incorrect = $incorrectCount
            unanswered = $unansweredCount
        }
    }

    $answeredCount = $totalCorrect + $totalIncorrect
    $accuracy = 0
    if ($answeredCount -gt 0) {
        $accuracy = [int][math]::Round(($totalCorrect / $answeredCount) * 100)
    }

    return @{
        title = $State.title
        phase = $State.phase
        currentQuestion = $State.current_question
        questions = @($State.questions)
        participants = $participants
        questionStats = $questionStats
        summary = @{
            students = $State.participants.Count
            questions = $State.questions.Count
            correct = $totalCorrect
            incorrect = $totalIncorrect
            unanswered = $totalUnanswered
            accuracy = $accuracy
        }
    }
}

function Send-Response($Client, [int]$Status, [string]$ContentType, [byte[]]$Bytes, [string]$ExtraHeader = '') {
    $reason = switch ($Status) {
        200 { 'OK' }
        201 { 'Created' }
        400 { 'Bad Request' }
        401 { 'Unauthorized' }
        404 { 'Not Found' }
        405 { 'Method Not Allowed' }
        409 { 'Conflict' }
        413 { 'Payload Too Large' }
        422 { 'Unprocessable Entity' }
        default { 'Internal Server Error' }
    }
    $headers = "HTTP/1.1 $Status $reason`r`n"
    $headers += "Content-Type: $ContentType`r`n"
    $headers += "Content-Length: $($Bytes.Length)`r`n"
    $headers += "Connection: close`r`n"
    $headers += "X-Content-Type-Options: nosniff`r`n"
    if ($ContentType.StartsWith('application/json')) {
        $headers += "Cache-Control: no-store, private`r`n"
    } else {
        $headers += "Cache-Control: no-cache`r`n"
    }
    if ($ExtraHeader -ne '') {
        $headers += "$ExtraHeader`r`n"
    }
    $headers += "`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $stream = $Client.GetStream()
    $stream.Write($headerBytes, 0, $headerBytes.Length)
    if ($Bytes.Length -gt 0) {
        $stream.Write($Bytes, 0, $Bytes.Length)
    }
}

function Send-Json($Client, $Value, [int]$Status = 200, [string]$ExtraHeader = '') {
    $json = ConvertTo-Json -InputObject $Value -Depth 100 -Compress
    $bytes = $script:Utf8.GetBytes($json)
    Send-Response $Client $Status 'application/json; charset=utf-8' $bytes $ExtraHeader
}

function Send-Error($Client, [string]$Message, [int]$Status) {
    Send-Json $Client @{ error = $Message } $Status
}

function Read-HttpRequest($Client) {
    $stream = $Client.GetStream()
    $stream.ReadTimeout = 10000
    $headerBytes = New-Object 'System.Collections.Generic.List[byte]'
    $marker = @(13, 10, 13, 10)
    $foundHeader = $false
    while ($headerBytes.Count -lt 32768) {
        $nextByte = $stream.ReadByte()
        if ($nextByte -lt 0) {
            break
        }
        $headerBytes.Add([byte]$nextByte)
        $count = $headerBytes.Count
        if ($count -ge 4 -and $headerBytes[$count - 4] -eq 13 -and $headerBytes[$count - 3] -eq 10 -and $headerBytes[$count - 2] -eq 13 -and $headerBytes[$count - 1] -eq 10) {
            $foundHeader = $true
            break
        }
    }
    if (-not $foundHeader) {
        throw 'The browser sent an incomplete HTTP header.'
    }

    $headerText = [System.Text.Encoding]::ASCII.GetString($headerBytes.ToArray(), 0, $headerBytes.Count - 4)
    $lines = $headerText -split "`r`n"
    $requestLine = $lines[0] -split ' ', 3
    if ($requestLine.Count -lt 2) {
        throw 'The browser sent an invalid HTTP request.'
    }
    $headers = @{}
    foreach ($line in $lines | Select-Object -Skip 1) {
        $separator = $line.IndexOf(':')
        if ($separator -gt 0) {
            $headers[$line.Substring(0, $separator).Trim().ToLowerInvariant()] = $line.Substring($separator + 1).Trim()
        }
    }
    if ($headers.ContainsKey('transfer-encoding')) {
        throw 'Chunked browser requests are not supported.'
    }
    $bodyLength = 0
    if ($headers.ContainsKey('content-length')) {
        if (-not [int]::TryParse($headers['content-length'], [ref]$bodyLength) -or $bodyLength -lt 0) {
            throw 'The browser sent an invalid content length.'
        }
    }
    if ($bodyLength -gt 1048576) {
        throw 'The request body is too large.'
    }
    $bodyBytes = New-Object byte[] $bodyLength
    $offset = 0
    while ($offset -lt $bodyLength) {
        $received = $stream.Read($bodyBytes, $offset, $bodyLength - $offset)
        if ($received -le 0) {
            throw 'The browser disconnected before sending its full request.'
        }
        $offset += $received
    }

    return @{
        method = $requestLine[0].ToUpperInvariant()
        target = [string]$requestLine[1]
        headers = $headers
        body = [System.Text.Encoding]::UTF8.GetString($bodyBytes)
    }
}

function Get-QueryValue([string]$Query, [string]$Name) {
    foreach ($piece in $Query.TrimStart('?').Split('&')) {
        if ($piece -eq '') {
            continue
        }
        $parts = $piece.Split('=', 2)
        $key = [System.Uri]::UnescapeDataString($parts[0].Replace('+', ' '))
        if ($key -ceq $Name) {
            if ($parts.Count -gt 1) {
                return [System.Uri]::UnescapeDataString($parts[1].Replace('+', ' '))
            }
            return ''
        }
    }
    return ''
}

function Get-RequestBody($Request) {
    if ($Request.body -eq '') {
        return @{}
    }
    try {
        $parsed = ConvertFrom-Json -InputObject $Request.body
    } catch {
        return $null
    }
    if ($parsed -isnot [System.Management.Automation.PSCustomObject]) {
        return $null
    }
    return (ConvertTo-PlainValue $parsed)
}

function Get-SessionId($Request) {
    if (-not $Request.headers.ContainsKey('cookie')) {
        return ''
    }
    foreach ($piece in $Request.headers['cookie'].Split(';')) {
        $parts = $piece.Trim().Split('=', 2)
        if ($parts[0] -ceq 'classquiz_host') {
            if ($parts.Count -gt 1) {
                return $parts[1]
            }
        }
    }
    return ''
}

function Test-HostSession($Request) {
    $sessionId = Get-SessionId $Request
    return $sessionId -ne '' -and $script:HostSessions.ContainsKey($sessionId)
}

function Get-HostPassword {
    if (-not (Test-Path -LiteralPath $script:PasswordFile)) {
        throw 'The host-password.txt file is missing. Restore it from the app folder.'
    }
    return (Get-Content -LiteralPath $script:PasswordFile -Raw -Encoding UTF8).TrimEnd("`r", "`n")
}

function Get-StudentState($State, [string]$Token, $Client) {
    $participant = Find-Participant $State $Token
    if ($null -eq $participant) {
        Send-Error $Client 'This student registration is no longer available. Please register again.' 404
        return
    }
    Send-Json $Client (Get-StudentSnapshot $State $participant)
}

function Get-HostState($State, $Client) {
    Send-Json $Client (Get-HostSnapshot $State)
}

function Test-ValidId($Value) {
    return $Value -is [string] -and $Value -match '^[a-zA-Z0-9_-]{1,80}$'
}

function Invoke-Api($Client, $Request, [string]$Action) {
    $method = $Request.method
    $body = $null

    if ($method -eq 'POST') {
        $body = Get-RequestBody $Request
        if ($null -eq $body) {
            Send-Error $Client 'The request body must be valid JSON.' 400
            return
        }
    }

    if ($method -eq 'GET' -and $Action -eq 'auth_status') {
        Send-Json $Client @{ authenticated = (Test-HostSession $Request) }
        return
    }
    if ($method -eq 'GET' -and $Action -eq 'host_state') {
        if (-not (Test-HostSession $Request)) {
            Send-Error $Client 'Please sign in to the host page.' 401
            return
        }
        Get-HostState (Get-State) $Client
        return
    }
    if ($method -ne 'POST') {
        Send-Response $Client 405 'application/json; charset=utf-8' $script:Utf8.GetBytes('{"error":"This request method is not allowed."}') 'Allow: POST'
        return
    }

    if ($Action -eq 'host_login') {
        if (-not [string]::Equals([string]$body.password, (Get-HostPassword), [System.StringComparison]::Ordinal)) {
            Send-Error $Client 'That host password is not correct.' 401
            return
        }
        $sessionId = New-RandomHex 32
        $script:HostSessions[$sessionId] = $true
        Send-Json $Client @{ ok = $true } 200 "Set-Cookie: classquiz_host=$sessionId; Path=/; HttpOnly; SameSite=Strict"
        return
    }
    if ($Action -eq 'host_logout') {
        $sessionId = Get-SessionId $Request
        if (-not $script:HostSessions.ContainsKey($sessionId)) {
            Send-Error $Client 'Please sign in to the host page.' 401
            return
        }
        $script:HostSessions.Remove($sessionId)
        Send-Json $Client @{ ok = $true } 200 'Set-Cookie: classquiz_host=; Path=/; Max-Age=0; HttpOnly; SameSite=Strict'
        return
    }
    if ($Action -eq 'student_state') {
        Get-StudentState (Get-State) ([string]$body.token) $Client
        return
    }
    if ($Action -eq 'register') {
        $nickname = ([string]$body.nickname).Trim()
        if ($nickname -eq '' -or (Get-TextLength $nickname) -gt 32) {
            Send-Error $Client 'Choose a nickname between 1 and 32 characters long.' 422
            return
        }
        $state = Get-State
        if ($state.phase -notin @('draft', 'running')) {
            Send-Error $Client 'This quiz has finished. Ask the host to reset it before joining.' 409
            return
        }
        foreach ($participant in $state.participants) {
            if (Test-SameText ([string]$participant.nickname) $nickname) {
                Send-Error $Client 'That nickname is already in use. Try adding an initial or number.' 409
                return
            }
        }
        $token = New-RandomHex 32
        $participant = @{
            id = (New-RandomHex 12)
            nickname = $nickname
            token_hash = (Get-Sha256 $token)
            joined_at = [DateTime]::UtcNow.ToString('o')
        }
        $state.participants = @($state.participants) + @($participant)
        Save-State $state
        Send-Json $Client @{ token = $token; nickname = $nickname } 201
        return
    }
    if ($Action -eq 'answer') {
        $questionId = [string]$body.question_id
        $optionId = [string]$body.option_id
        if (-not (Test-ValidId $questionId) -or -not (Test-ValidId $optionId)) {
            Send-Error $Client 'Choose one of the available answer options.' 422
            return
        }
        $state = Get-State
        $participant = Find-Participant $state ([string]$body.token)
        if ($null -eq $participant) {
            Send-Error $Client 'Your registration could not be found. Please register again.' 404
            return
        }
        if ($state.phase -ne 'running' -or $state.current_question -ge $state.questions.Count) {
            Send-Error $Client 'The host has not opened a question yet.' 409
            return
        }
        $question = $state.questions[$state.current_question]
        if ($question.id -cne $questionId) {
            Send-Error $Client 'That question or answer is no longer active.' 409
            return
        }
        $optionFound = $false
        foreach ($option in $question.options) {
            if ($option.id -ceq $optionId) {
                $optionFound = $true
                break
            }
        }
        if (-not $optionFound) {
            Send-Error $Client 'That question or answer is no longer active.' 409
            return
        }
        if (-not $state.answers.ContainsKey($participant.id)) {
            $state.answers[$participant.id] = @{}
        }
        if ($state.answers[$participant.id].ContainsKey($questionId)) {
            Send-Error $Client 'You have already answered this question.' 409
            return
        }
        $state.answers[$participant.id][$questionId] = $optionId
        Save-State $state
        Send-Json $Client @{ ok = $true }
        return
    }

    if (-not (Test-HostSession $Request)) {
        Send-Error $Client 'Please sign in to the host page.' 401
        return
    }

    if ($Action -eq 'save_quiz') {
        $title = ([string]$body.title).Trim()
        if ($title -eq '' -or (Get-TextLength $title) -gt 80) {
            Send-Error $Client 'The quiz title must be between 1 and 80 characters.' 422
            return
        }
        if ($null -eq $body.questions -or $body.questions.Count -gt 100) {
            Send-Error $Client 'A quiz can contain up to 100 questions.' 422
            return
        }
        $questions = @()
        foreach ($inputQuestion in $body.questions) {
            if (-not (Test-ValidId $inputQuestion.id) -or [string]::IsNullOrWhiteSpace([string]$inputQuestion.prompt) -or (Get-TextLength ([string]$inputQuestion.prompt)) -gt 500 -or $null -eq $inputQuestion.options -or $inputQuestion.options.Count -lt 2 -or $inputQuestion.options.Count -gt 6) {
                Send-Error $Client 'Each question needs text (up to 500 characters) and between 2 and 6 options.' 422
                return
            }
            $options = @()
            $optionIds = @()
            foreach ($inputOption in $inputQuestion.options) {
                if (-not (Test-ValidId $inputOption.id) -or [string]::IsNullOrWhiteSpace([string]$inputOption.text) -or (Get-TextLength ([string]$inputOption.text)) -gt 200) {
                    Send-Error $Client 'Each option needs text (up to 200 characters).' 422
                    return
                }
                $optionIds += [string]$inputOption.id
                $options += @{
                    id = [string]$inputOption.id
                    text = ([string]$inputOption.text).Trim()
                }
            }
            if ($optionIds -notcontains [string]$inputQuestion.correct_option_id) {
                Send-Error $Client 'Choose one of the question options as the correct answer.' 422
                return
            }
            $questions += @{
                id = [string]$inputQuestion.id
                prompt = ([string]$inputQuestion.prompt).Trim()
                options = $options
                correct_option_id = [string]$inputQuestion.correct_option_id
            }
        }
        $state = Get-State
        if ($state.phase -ne 'draft') {
            Send-Error $Client 'Questions can only be edited while the quiz is waiting to launch.' 409
            return
        }
        $state.title = $title
        $state.questions = $questions
        Save-State $state
        Send-Json $Client @{ ok = $true }
        return
    }
    if ($Action -eq 'launch') {
        $state = Get-State
        if ($state.phase -ne 'draft') {
            Send-Error $Client 'Reset the quiz before launching it again.' 409
            return
        }
        if ($state.questions.Count -eq 0) {
            Send-Error $Client 'Add and save at least one question before launching.' 422
            return
        }
        $state.phase = 'running'
        $state.current_question = 0
        $state.answers = @{}
        Save-State $state
        Send-Json $Client @{ ok = $true }
        return
    }
    if ($Action -eq 'advance' -or $Action -eq 'previous') {
        $state = Get-State
        if ($state.phase -ne 'running') {
            Send-Error $Client 'There is no active quiz to navigate.' 409
            return
        }
        if ($Action -eq 'previous') {
            $state.current_question = [math]::Max(0, $state.current_question - 1)
        } elseif ($state.current_question + 1 -ge $state.questions.Count) {
            $state.phase = 'finished'
        } else {
            $state.current_question++
        }
        Save-State $state
        Send-Json $Client @{ ok = $true }
        return
    }
    if ($Action -eq 'reset') {
        $state = Get-State
        $state.phase = 'draft'
        $state.current_question = 0
        $state.participants = @()
        $state.answers = @{}
        Save-State $state
        Send-Json $Client @{ ok = $true }
        return
    }
    Send-Error $Client 'Unknown API action.' 404
}

function Invoke-Request($Client) {
    $request = Read-HttpRequest $Client
    $uri = [System.Uri]('http://localhost' + $request.target)
    $path = $uri.AbsolutePath
    if ($path -eq '/') {
        $path = '/host.html'
    }
    if ($path -eq '/api') {
        Invoke-Api $Client $request (Get-QueryValue $uri.Query 'action')
        return
    }

    # Only these browser files are public. The saved results, password, and
    # PowerShell server code are never served as downloadable files.
    $publicFiles = @{
        '/host.html' = @{ path = 'host.html'; type = 'text/html; charset=utf-8' }
        '/student.html' = @{ path = 'student.html'; type = 'text/html; charset=utf-8' }
        '/assets/style.css' = @{ path = 'assets/style.css'; type = 'text/css; charset=utf-8' }
        '/assets/app.js' = @{ path = 'assets/app.js'; type = 'application/javascript; charset=utf-8' }
    }
    if ($request.method -ne 'GET' -or -not $publicFiles.ContainsKey($path)) {
        Send-Error $Client 'Page not found.' 404
        return
    }
    $filePath = Join-Path $script:ProjectFolder $publicFiles[$path].path
    if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
        Send-Error $Client 'A required app file is missing. Restore the complete ClassQuiz folder.' 404
        return
    }
    $fileBytes = [System.IO.File]::ReadAllBytes($filePath)
    Send-Response $Client 200 $publicFiles[$path].type $fileBytes
}

function Get-LanAddresses {
    $addresses = @()
    foreach ($adapter in [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($adapter.OperationalStatus -ne [System.Net.NetworkInformation.OperationalStatus]::Up) {
            continue
        }
        foreach ($unicast in $adapter.GetIPProperties().UnicastAddresses) {
            if ($unicast.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and -not [System.Net.IPAddress]::IsLoopback($unicast.Address)) {
                $addresses += $unicast.Address.ToString()
            }
        }
    }
    return $addresses
}

$listener = $null
$port = 8000
while ($port -le 8010) {
    try {
        $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Any, $port)
        $listener.Start()
        break
    } catch {
        if ($null -ne $listener) {
            $listener.Stop()
        }
        $listener = $null
        $port++
    }
}
if ($null -eq $listener) {
    Write-Host 'Could not find a free port between 8000 and 8010. Close another app using those ports and try again.' -ForegroundColor Red
    Read-Host 'Press Enter to close'
    exit 1
}

Write-Host ''
Write-Host 'ClassQuiz is ready. Keep this window open while your class is playing.' -ForegroundColor Green
Write-Host "Host page:    http://localhost:$port/host.html"
Write-Host 'Student links for devices on this Wi-Fi:'
$lanAddresses = @(Get-LanAddresses)
if ($lanAddresses.Count -eq 0) {
    Write-Host "  http://<this-laptop's-Wi-Fi-IP>:$port/student.html"
} else {
    foreach ($address in $lanAddresses) {
        Write-Host "  http://${address}:$port/student.html"
    }
}
Write-Host 'Allow Windows Firewall access on Private networks if it asks.' -ForegroundColor Yellow
Write-Host 'Press Ctrl+C in this window to stop the server.'
Write-Host ''
try {
    Start-Process "http://localhost:$port/host.html" | Out-Null
} catch {
    Write-Host 'Open the host page URL above in your browser.'
}

try {
    while ($true) {
        $client = $listener.AcceptTcpClient()
        try {
            Invoke-Request $client
        } catch {
            Write-Host ("Request error: " + $_.Exception.Message) -ForegroundColor Red
            try {
                Send-Error $client 'The server could not complete that request. Check the server window for details.' 500
            } catch {
                # A disconnected browser may no longer accept an error response.
            }
        } finally {
            $client.Close()
        }
    }
} finally {
    $listener.Stop()
}
