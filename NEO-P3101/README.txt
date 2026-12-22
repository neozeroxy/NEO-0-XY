# ClassQuiz

A portable classroom quiz app for Windows 10 64-bit. The laptop hosts the game over the classroom Wi-Fi; students use the browser on their phones. Windows PowerShell is built into Windows 10, so the host does not need PHP, a database, an installer, or internet access.

## Start the game

1. Copy the complete `NEO-P3101` folder to the Windows 10 laptop. Keep the files and `assets` folder together; store it somewhere writable such as Desktop or Documents.
2. Open `host-password.txt` and change the host password if you want a different one.
3. Double-click `run-windows.bat`.
4. If Windows Firewall asks, allow PowerShell to communicate on **Private networks**.
5. The laptop opens the host page in its browser. The server window prints student links such as `http://192.168.1.25:8000/student.html`. Give the matching link to students on the same Wi-Fi.
6. Keep the server window open during the quiz. Press **Ctrl+C** in that window to stop it.

The app automatically finds the laptop's current Wi-Fi address. If port 8000 is already being used, it tries ports 8001 through 8010 and prints the working links. Phones must be able to connect to other devices on the Wi-Fi; some school/guest networks isolate devices and need their administrator to enable local-device access.

## How to play

- Add a title and questions, fill in at least two options per question, and select the correct option.
- Save the questions, let students register nicknames, and choose **Launch quiz** when ready.
- Use **Next question** and **Previous** to move the class together. Each student may answer each question once.
- The host page shows students, individual answer details, and class statistics. Students see their results after the host finishes the quiz.
- **Reset for a new class** removes the students and results but keeps the questions.

## Data and customization

The app creates `storage/classquiz.json` in this folder. It stores quiz questions, registered students, and answers locally. Copy the whole folder to preserve the data on another laptop. Stop the server before backing up, editing, or removing the storage file.

Change the colors and font in the variables at the top of `assets/style.css`. The host and student page layouts are in `host.html` and `student.html`, and browser interactions are in `assets/app.js`. The PowerShell server and its comments are in `server.ps1`.

`run-windows.bat` starts the standalone PowerShell app. It does not use PHP or any other runtime that must be installed separately.
