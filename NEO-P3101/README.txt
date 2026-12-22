# ClassQuiz

A small, local-first classroom quiz app. The host writes questions in one browser page; students join from their own devices on the same Wi-Fi. PHP serves both pages and a small JSON API, while the quiz and class results are saved on the host computer.

## What you need

- Windows 10
- PHP 8.1 or newer on the host computer, with the standard JSON extension enabled
- No database server, package manager, internet connection, or cloud account

The other computers only need a modern web browser and access to the same Wi-Fi.

## Start the app on Windows

1. Copy the complete `games` folder to the host computer. Keep its file and folder structure intact.
2. Install PHP on the host computer if it is not already installed. In PowerShell, check it with `php -v`. If Windows does not recognize `php`, add the folder containing `php.exe` to the Windows `PATH`, or run PHP using its full path.
3. Open PowerShell in the copied `games` folder.
4. Set the host password in `config.php` to a password for your class. That setting travels with the folder when you copy the app.
5. Double-click `run-windows.bat`, or start the local web server manually:

   ```powershell
   php -S 0.0.0.0:8000
   ```

   Keep the server window open while the class is playing. Stop the server with **Ctrl+C** when finished.
6. On the host computer, open <http://localhost:8000/host.php> and sign in with the password you set in `config.php`.
7. To find the address students should use, run `ipconfig` in another PowerShell window and find the host computer's IPv4 address under its Wi-Fi adapter (for example, `192.168.1.25`).
8. Students open `http://192.168.1.25:8000/student.php` in their browser, replacing the example address with the host's address.

The first time PHP starts, Windows Firewall may ask whether to allow network access. Allow it on **Private networks**. The host and students must be on the same Wi-Fi network; some school networks isolate devices from one another, in which case the network administrator must allow local device-to-device connections.

## Using the app

- Add a quiz title, questions, answer options, and choose the correct option with its circle. Save the quiz, then launch it when students have registered.
- Share the student URL with the class. Each student registers one nickname in their browser and stays on that page.
- Move the whole class through questions with **Next question**. Students can submit one answer per question; their result is shown after the host finishes the quiz.
- The host page shows who has registered, each student's detailed answers, and class totals per question. Both pages refresh automatically about every two seconds.
- Use **Reset for a new class** to remove the current students and results while keeping the questions. This action cannot be undone.

## Where your data lives

The app creates `storage/classquiz.php` and `storage/classquiz.lock` the first time it is used. They hold the saved quiz, registered nicknames, and results on the host computer. Keep the entire folder, including `storage`, together when moving or backing up the app. Copying the folder to another computer copies its saved class data too.

Do not edit or remove the storage files while the server is running. Keep a backup of the complete folder if you want to preserve results. To start completely fresh, stop the server and remove `storage/classquiz.php` and `storage/classquiz.lock`.

## Make it yours

- Change the colors, font, panel corners, and shadows in the variables at the top of `assets/style.css`.
- `host.php` and `student.php` define the two page layouts.
- `assets/app.js` handles the browser interactions and automatic updates.
- `api.php` and `lib.php` handle requests, quiz rules, and local persistence.
- `config.php` contains the host password setting.
