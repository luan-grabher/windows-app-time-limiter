<#
.SYNOPSIS
INSTALADOR AVANÇADO DE LIMITADOR DE TEMPO PARA JOGOS
.DESCRIPTION
Cria serviço de monitoramento com bloqueio baseado em tempo diário
#>

# Requer admin
if (-NOT ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole] "Administrator")) {
    Write-Host "EXECUTE COMO ADMINISTRADOR!" -ForegroundColor Red
    Start-Sleep 3
    exit
}

# Configurações
$installDir = "$env:ProgramData\GameLimiter"
$configPath = "$installDir\config.json"
$scriptPath = "$installDir\GameLimiter.ps1"
$logDir = "$installDir\Logs"

# Criar estrutura de diretórios
New-Item -ItemType Directory -Path $installDir -Force | Out-Null
New-Item -ItemType Directory -Path $logDir -Force | Out-Null

# Configuração padrão
$defaultConfig = @{
    Processes = @(
        @{
            Name = "VALORANT"
            DailyLimit = 120  # minutos
        }
    )
    CheckInterval = 5  # minutos
}

# Salvar configuração padrão
$defaultConfig | ConvertTo-Json -Depth 3 | Out-File $configPath -Force

# Gerar script de monitoramento
@'
using namespace System.Windows.Forms
using namespace System.Runtime.InteropServices

Add-Type @"
using System;
using System.Runtime.InteropServices;
public class WindowHelper {
    [DllImport("user32.dll")]
    public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    
    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();
}
"@

$configPath = "$PSScriptRoot\config.json"
$global:notifiedProcesses = @()

function Show-Notification {
    param($Title, $Message)
    [void][System.Reflection.Assembly]::LoadWithPartialName("System.Windows.Forms")
    $notify = New-Object System.Windows.Forms.NotifyIcon
    $notify.Icon = [System.Drawing.SystemIcons]::Information
    $notify.Visible = $true
    $notify.ShowBalloonTip(10000, $Title, $Message, [System.Windows.Forms.ToolTipIcon]::Warning)
    Start-Sleep 10
    $notify.Dispose()
}

function Minimize-Game {
    param($processName)
    Get-Process -Name $processName -ErrorAction SilentlyContinue | ForEach-Object {
        $hwnd = $_.MainWindowHandle
        if ($hwnd -ne [IntPtr]::Zero -and $hwnd -eq [WindowHelper]::GetForegroundWindow()) {
            [WindowHelper]::ShowWindow($hwnd, 6)  # SW_MINIMIZE
        }
    }
}

# Loop principal
while($true) {
    try {
        $config = Get-Content $configPath | ConvertFrom-Json
        $today = (Get-Date).ToString("yyyy-MM-dd")
        $logFile = "$PSScriptRoot\Logs\$today.csv"
        
        # Inicializar log diário
        if (-not (Test-Path $logFile)) {
            "ProcessName,SessionStart,SessionEnd,DurationMinutes" | Out-File $logFile
        }
        
        $logData = Import-Csv $logFile -ErrorAction SilentlyContinue
        
        foreach ($procConfig in $config.Processes) {
            $procName = $procConfig.Name
            $dailyLimit = $procConfig.DailyLimit
            $isRunning = $false
            
            # Calcular tempo total hoje
            $totalMinutes = ($logData | Where-Object { 
                $_.ProcessName -eq $procName -and $_.SessionEnd
            } | Measure-Object -Property DurationMinutes -Sum).Sum
            
            # Verificar se o processo está ativo
            $process = Get-Process -Name $procName -ErrorAction SilentlyContinue
            if ($process) {
                $isRunning = $true
                
                # Verificar se é uma nova sessão
                $activeSession = $logData | Where-Object {
                    $_.ProcessName -eq $procName -and $_.SessionEnd -eq ""
                }
                
                if (-not $activeSession) {
                    $sessionID = [guid]::NewGuid().ToString()
                    [PSCustomObject]@{
                        ProcessName = $procName
                        SessionStart = (Get-Date).ToString("o")
                        SessionEnd = ""
                        DurationMinutes = ""
                    } | Export-Csv $logFile -Append -NoTypeInformation
                    
                    # Recarregar dados
                    $logData = Import-Csv $logFile -ErrorAction SilentlyContinue
                }
            }
            
            # Verificar limite de tempo
            if ($totalMinutes -ge $dailyLimit -and $isRunning) {
                Minimize-Game $procName
                if (-not ($global:notifiedProcesses -contains $procName)) {
                    Show-Notification "Tempo Excedido!" "Você excedeu o tempo diário de $dailyLimit minutos para $procName"
                    $global:notifiedProcesses += $procName
                }
            }
        }
        
        # Atualizar sessões ativas
        $logData | Where-Object { $_.SessionEnd -eq "" } | ForEach-Object {
            $procName = $_.ProcessName
            if (-not (Get-Process -Name $procName -ErrorAction SilentlyContinue)) {
                $sessionStart = [datetime]::Parse($_.SessionStart)
                $duration = [math]::Round((Get-Date - $sessionStart).TotalMinutes, 1)
                $_.SessionEnd = (Get-Date).ToString("o")
                $_.DurationMinutes = $duration
            }
        }
        
        $logData | Export-Csv $logFile -Force -NoTypeInformation
    }
    catch {
        "$(Get-Date) - ERROR: $_" | Out-File "$PSScriptRoot\error.log" -Append
    }
    
    # Aguardar intervalo
    Start-Sleep ($config.CheckInterval * 60)
}
'@ | Out-File $scriptPath -Encoding UTF8

# Criar tarefa agendada
$taskAction = New-ScheduledTaskAction -Execute "pwsh.exe" -Argument "-WindowStyle Hidden -ExecutionPolicy Bypass -File `"$scriptPath`""
$taskTrigger = New-ScheduledTaskTrigger -AtStartup
$taskSettings = New-ScheduledTaskSettingsSet -StartWhenAvailable -DontStopOnIdleEnd -AllowStartIfOnBatteries

Register-ScheduledTask `
    -TaskName "GameLimiter" `
    -Action $taskAction `
    -Trigger $taskTrigger `
    -Settings $taskSettings `
    -RunLevel "Highest" -Force | Out-Null

# Iniciar serviço imediatamente
Start-ScheduledTask -TaskName "GameLimiter"

Write-Host "`nINSTALAÇÃO COMPLETA!`n" -ForegroundColor Green
Write-Host "Diretório: $installDir"
Write-Host "Config: $configPath"
Write-Host "Logs: $logDir"
Write-Host "`nPara editar configuração:"
Write-Host "  notepad `"$configPath`""

# Script de desinstalação
@'
# Desinstalador
Stop-ScheduledTask -TaskName "GameLimiter" -ErrorAction SilentlyContinue
Unregister-ScheduledTask -TaskName "GameLimiter" -Confirm:$false
Remove-Item "$env:ProgramData\GameLimiter" -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "Game Limiter removido com sucesso!" -ForegroundColor Green
'@ | Out-File "$installDir\Uninstall.ps1" -Encoding UTF8

Write-Host "`nDesinstalar: .\Uninstall.ps1`n"
Start-Sleep 3