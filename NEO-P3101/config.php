<?php
declare(strict_types=1);

// Change this password before sharing the host page with your class.
// You can also set CLASSQUIZ_HOST_PASSWORD in the server environment.
const CLASSQUIZ_DEFAULT_HOST_PASSWORD = '@Neozeroxy';

function classquiz_host_password(): string
{
    $fromEnvironment = getenv('CLASSQUIZ_HOST_PASSWORD');

    return $fromEnvironment !== false && $fromEnvironment !== ''
        ? $fromEnvironment
        : CLASSQUIZ_DEFAULT_HOST_PASSWORD;
}
