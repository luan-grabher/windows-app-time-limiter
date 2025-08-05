# windows-app-time-limiter
Notify the user after "X time" of use an program.


# Uninstall

```bash
schtasks /delete /tn "GameLimiter" /f
rmdir /s /q "%ProgramData%\GameLimiter"
```