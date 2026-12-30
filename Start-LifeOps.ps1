$ErrorActionPreference = "Stop"
$Port = 8765
$ExpectedHost = "127.0.0.1:$Port"
$ExpectedOrigin = "http://$ExpectedHost"
$IndexPath = Join-Path $PSScriptRoot "index.html"

if (-not (Test-Path -LiteralPath $IndexPath -PathType Leaf)) {
    throw "LifeOps index.html was not found beside this script."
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
    } | ConvertTo-Json -Depth 5 -Compress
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
Write-Host "This local agent reads system metrics only. Press Ctrl+C to stop it."
Start-Process $url

try {
    while ($true) {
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
                            $body = [System.Text.Encoding]::UTF8.GetBytes((Get-LifeOpsMetrics))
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
