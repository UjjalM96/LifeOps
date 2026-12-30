$ErrorActionPreference = "Stop"
$Port = 8765
$ExpectedHost = "127.0.0.1:$Port"
$ExpectedOrigin = "http://$ExpectedHost"
$IndexPath = Join-Path $PSScriptRoot "index.html"
$IdleThresholdSeconds = 300

if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
    throw "LifeOps index.html was not found beside this script."
}

if ($null -eq ("LifeOpsNative" -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;

public static class LifeOpsNative
{
    [StructLayout(LayoutKind.Sequential)]
    public struct LASTINPUTINFO
    {
        public uint cbSize;
        public uint dwTime;
    }

    [DllImport("user32.dll", SetLastError = true)]
    public static extern bool GetLastInputInfo(ref LASTINPUTINFO inputInfo);

    [DllImport("user32.dll")]
    public static extern IntPtr GetForegroundWindow();

    [DllImport("user32.dll")]
    public static extern uint GetWindowThreadProcessId(IntPtr windowHandle, out uint processId);
}
'@
}

$script:UsageState = @{
    startedAt = [datetime]::UtcNow
    lastSampleAt = [datetime]::UtcNow
    activeSeconds = 0.0
    idleSeconds = 0.0
    trackedSessions = 0
    currentMode = "idle"
    applications = @{}
    error = $null
}

function Get-ForegroundApplicationName {
    $windowHandle = [LifeOpsNative]::GetForegroundWindow()
    if ($windowHandle -eq [IntPtr]::Zero) {
        return "Desktop"
    }

    [uint32]$processId = 0
    $null = [LifeOpsNative]::GetWindowThreadProcessId($windowHandle, [ref]$processId)
    if ($processId -eq 0) {
        return "Desktop"
    }

    $process = Get-Process -Id $processId -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($null -eq $process) {
        return "Unknown application"
    }

    return [string]$process.ProcessName
}

function Update-LifeOpsUsage {
    $now = [datetime]::UtcNow
    $elapsedSeconds = ($now - $script:UsageState.lastSampleAt).TotalSeconds
    $script:UsageState.lastSampleAt = $now
    $elapsedSeconds = [math]::Max(0, [math]::Min($elapsedSeconds, 5))
    if ($elapsedSeconds -eq 0) {
        return
    }

    $inputInfo = [LifeOpsNative+LASTINPUTINFO]::new()
    $inputInfo.cbSize = [uint32][Runtime.InteropServices.Marshal]::SizeOf($inputInfo)
    if (-not [LifeOpsNative]::GetLastInputInfo([ref]$inputInfo)) {
        throw "Windows did not return the last-input time."
    }
    $script:UsageState.error = $null

    $currentTick = [uint64]([Environment]::TickCount64 % 4294967296)
    $idleMilliseconds = [int64]$currentTick - [int64]$inputInfo.dwTime
    if ($idleMilliseconds -lt 0) {
        $idleMilliseconds += 4294967296
    }

    if ($idleMilliseconds -ge ($IdleThresholdSeconds * 1000)) {
        $script:UsageState.idleSeconds += $elapsedSeconds
        $script:UsageState.currentMode = "idle"
        return
    }

    if ($script:UsageState.currentMode -eq "idle") {
        $script:UsageState.trackedSessions = [int]$script:UsageState.trackedSessions + 1
    }
    $script:UsageState.activeSeconds += $elapsedSeconds
    $applicationName = Get-ForegroundApplicationName
    if (-not $script:UsageState.applications.ContainsKey($applicationName)) {
        $script:UsageState.applications[$applicationName] = 0.0
    }
    $script:UsageState.applications[$applicationName] += $elapsedSeconds
    $script:UsageState.currentMode = "active"
    $script:UsageState.error = $null
}

function Get-LifeOpsUsage {
    $applications = @(
        $script:UsageState.applications.GetEnumerator() |
            Sort-Object -Property Value -Descending |
            Select-Object -First 10 |
            ForEach-Object {
                [pscustomobject]@{
                    name = [string]$_.Key
                    seconds = [math]::Round([double]$_.Value, 1)
                }
            }
    )

    [pscustomobject]@{
        startedAt = $script:UsageState.startedAt.ToString("o")
        idleThresholdSeconds = $IdleThresholdSeconds
        activeSeconds = [math]::Round([double]$script:UsageState.activeSeconds, 1)
        idleSeconds = [math]::Round([double]$script:UsageState.idleSeconds, 1)
        trackedSessions = [int]$script:UsageState.trackedSessions
        applications = $applications
        error = $script:UsageState.error
    }
}

function Get-LifeOpsMetrics {
    $operatingSystem = Get-CimInstance -ClassName Win32_OperatingSystem
    $processor = Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" |
        Select-Object -First 1

    if ($null -eq $processor) {
        throw "Windows did not return total CPU utilization."
    }

    $totalMemoryBytes = [int64]$operatingSystem.TotalVisibleMemorySize * 1024
    $availableMemoryBytes = [int64]$operatingSystem.FreePhysicalMemory * 1024
    if ($totalMemoryBytes -le 0) {
        throw "Windows did not return physical memory information."
    }

    $drives = @(
        Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DriveType=3" |
            Where-Object { $_.Size -gt 0 } |
            ForEach-Object {
                [pscustomobject]@{
                    drive = [string]$_.DeviceID
                    sizeBytes = [int64]$_.Size
                    freeBytes = [int64]$_.FreeSpace
                    usedPercent = [math]::Round((1 - ([double]$_.FreeSpace / [double]$_.Size)) * 100, 1)
                }
            }
    )

    $battery = Get-CimInstance -ClassName Win32_Battery | Select-Object -First 1
    if ($null -eq $battery) {
        $batteryInfo = [pscustomobject]@{
            present = $false
            chargePercent = $null
            status = "No battery detected"
        }
    }
    else {
        $batteryStates = @{
            1 = "Discharging"
            2 = "Connected to AC power"
            3 = "Fully charged"
            4 = "Low"
            5 = "Critical"
            6 = "Charging"
            7 = "Charging"
            8 = "Charging"
            9 = "Charging"
            10 = "Status unavailable"
            11 = "Partially charged"
        }
        $batteryStatus = $batteryStates[[int]$battery.BatteryStatus]
        if (-not $batteryStatus) {
            $batteryStatus = "Status unavailable"
        }
        $chargePercent = $null
        if ($null -ne $battery.EstimatedChargeRemaining) {
            $chargePercent = [double]$battery.EstimatedChargeRemaining
        }
        $batteryInfo = [pscustomobject]@{
            present = $true
            chargePercent = $chargePercent
            status = $batteryStatus
        }
    }

    $bootTime = [datetime]$operatingSystem.LastBootUpTime
    [pscustomobject]@{
        generatedAt = [datetime]::UtcNow.ToString("o")
        bootTime = $bootTime.ToUniversalTime().ToString("o")
        cpuPercent = [math]::Round([double]$processor.PercentProcessorTime, 1)
        memory = [pscustomobject]@{
            totalBytes = $totalMemoryBytes
            availableBytes = $availableMemoryBytes
            usedPercent = [math]::Round((1 - ([double]$availableMemoryBytes / [double]$totalMemoryBytes)) * 100, 1)
        }
        systemDrive = [string]$env:SystemDrive
        drives = $drives
        battery = $batteryInfo
    }
}

function Send-LifeOpsResponse {
    param(
        [System.IO.Stream]$Stream,
        [int]$StatusCode,
        [string]$Reason,
        [string]$ContentType,
        [byte[]]$Body
    )

    $headers = "HTTP/1.1 $StatusCode $Reason`r`n" +
        "Content-Type: $ContentType`r`n" +
        "Content-Length: $($Body.Length)`r`n" +
        "Cache-Control: no-store`r`n" +
        "Connection: close`r`n" +
        "X-Content-Type-Options: nosniff`r`n" +
        "Content-Security-Policy: default-src 'self'; connect-src 'self'; style-src 'self' 'unsafe-inline'; script-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'; frame-ancestors 'none'`r`n" +
        "`r`n"
    $headerBytes = [System.Text.Encoding]::ASCII.GetBytes($headers)
    $Stream.Write($headerBytes, 0, $headerBytes.Length)
    $Stream.Write($Body, 0, $Body.Length)
    $Stream.Flush()
}

$listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
try {
    $listener.Start()
}
catch {
    throw "Could not start LifeOps on port $Port. Close the other LifeOps instance or change the port: $($_.Exception.Message)"
}

$url = "$ExpectedOrigin/"
Write-Host "LifeOps is running at $url" -ForegroundColor Green
Write-Host "This local agent tracks active/idle time and foreground process names in memory only."
Write-Host "No window titles, keystrokes, screenshots or document contents are collected. Press Ctrl+C to stop."
Start-Process $url

try {
    while ($true) {
        try {
            Update-LifeOpsUsage
        }
        catch {
            $script:UsageState.error = $_.Exception.Message
            Write-Host "Usage tracking failed: $($_.Exception.Message)" -ForegroundColor Red
        }

        if (-not $listener.Pending()) {
            Start-Sleep -Seconds 1
            continue
        }

        $client = $listener.AcceptTcpClient()
        try {
            $stream = $client.GetStream()
            $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::ASCII, $false, 1024, $true)
            $requestLine = $reader.ReadLine()
            $headers = @{}
            $headerCount = 0
            while ($null -ne ($line = $reader.ReadLine()) -and $line.Length -gt 0) {
                $headerCount++
                if ($headerCount -gt 32 -or $line.Length -gt 8192) {
                    break
                }
                $separator = $line.IndexOf(":")
                if ($separator -gt 0) {
                    $headers[$line.Substring(0, $separator).Trim().ToLowerInvariant()] = $line.Substring($separator + 1).Trim()
                }
            }

            $statusCode = 200
            $reason = "OK"
            $contentType = "application/json; charset=utf-8"
            $body = [System.Text.Encoding]::UTF8.GetBytes('{"error":"Bad request."}')
            if ($headerCount -gt 32) {
                $statusCode = 400
                $reason = "Bad Request"
            }
            elseif ($null -eq $requestLine -or $headers["host"] -ne $ExpectedHost) {
                $statusCode = 400
                $reason = "Bad Request"
            }
            elseif ($headers.ContainsKey("origin") -and $headers["origin"] -ne $ExpectedOrigin) {
                $statusCode = 403
                $reason = "Forbidden"
            }
            else {
                $requestParts = $requestLine.Split(" ")
                if ($requestParts.Count -ne 3 -or $requestParts[0] -ne "GET") {
                    $statusCode = 405
                    $reason = "Method Not Allowed"
                }
                else {
                    $requestPath = $requestParts[1].Split("?")[0]
                    if ($requestPath -eq "/" -or $requestPath -eq "/index.html") {
                        $contentType = "text/html; charset=utf-8"
                        $body = [System.IO.File]::ReadAllBytes($IndexPath)
                    }
                    elseif ($requestPath -eq "/api/metrics") {
                        try {
                            $systemMetrics = Get-LifeOpsMetrics
                            $usage = Get-LifeOpsUsage
                            $payload = [pscustomobject]@{
                                systemMetrics = $systemMetrics
                                usage = $usage
                            }
                            $body = [System.Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json -Depth 7 -Compress))
                        }
                        catch {
                            Write-Host "Metrics collection failed: $($_.Exception.Message)" -ForegroundColor Red
                            $statusCode = 500
                            $reason = "Internal Server Error"
                            $body = [System.Text.Encoding]::UTF8.GetBytes('{"error":"Metrics collection failed. See the agent console."}')
                        }
                    }
                    else {
                        $statusCode = 404
                        $reason = "Not Found"
                        $body = [System.Text.Encoding]::UTF8.GetBytes('{"error":"Not found."}')
                    }
                }
            }

            Send-LifeOpsResponse -Stream $stream -StatusCode $statusCode -Reason $reason -ContentType $contentType -Body $body
            $reader.Dispose()
        }
        finally {
            $client.Dispose()
        }
    }
}
finally {
    $listener.Stop()
}
